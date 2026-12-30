const fs = require('fs'), path = require('path'), Anthropic = require('@anthropic-ai/sdk').default;
const root = path.join(__dirname, '../..');
const source = fs.readFileSync(path.join(root, 'supabase/functions/ai/index.ts'), 'utf8');
const body = source.match(/function claudeSchema\(s: any\): any \{[\s\S]*?\n\}/)[0].replace(/: any/g, '').replace(/ as any/g, '');
const claudeSchema = new Function(body + '; return claudeSchema;')();
const swift = fs.readFileSync(path.join(root, 'native/CheatDays/Model/Assistant.swift'), 'utf8');
const amounts = fs.readFileSync(path.join(root, 'native/CheatDays/Model/Sanity.swift'), 'utf8').match(/static let amounts = "([^"]*)"/)[1];
const rules = swift.match(/static let rules = """\n([\s\S]*?)\n\s*"""/)[1].split('\n').map(l => l.trim()).join('\n').replace('\\(Sanity.amounts)', amounts);
const n = { type: 'number' }, s = { type: 'string' };
const obj = (props, desc) => Object.assign({ type: 'object', properties: props, required: Object.keys(props) }, desc ? { description: desc } : {});
const from = { type: 'string', enum: ['label', 'them', 'brand', 'estimate'], description: 'label: worked out from a nutrition label in the photos or chat; them: numbers they gave; brand: a specific packaged product (brand and name) with no label to hand, your best guess; estimate: otherwise' };
const schema = obj({
  reply: { type: 'string', description: "What you'd say back, warm. Logging food or a change: one to three sentences. A question or advice: a proper answer (see the rules). Always filled." },
  kind: { type: 'string', enum: ['answer', 'estimate', 'edit'] },
  estimate: obj({
    name: s, portion_g: n, unit: { type: 'string', enum: ['g', 'ml'] }, notes: s,
    shop: { type: 'string', description: "the shop, café, bakery or chain it's from, if they said or it shows (a logo, a bag); else empty" },
    size_unsure: { type: 'boolean', description: "true when nothing in the photo shows how big it is, or you can't tell how dense it is" },
    eaten_unsure: { type: 'boolean', description: "true when the only photo shows it finished or part eaten and you can't tell how much they had (the parts are then the full serving)" },
    side_sauce: { type: 'string', description: 'the one sauce or condiment usually served on the side with this that you left out because it isn\'t on the food and they didn\'t mention it, as a food name ("Hoisin sauce"); else empty' },
    shop_items: { type: 'string', description: 'with a shop: each thing as the shop sells it and how many, like "Kabana croissant x1; Tiramisu cream cake bites x4"; when they said the weight they had of one, that weight instead of how many ("Large chips 125g"); else empty' },
    parts: { type: 'array', description: 'each component, including oil, butter and the sauces in or on it as their own parts', items: obj({
      name: s, usda_name: s, grams: { type: 'number', description: 'as eaten (cooked weight)' }, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from,
      size: s, tags: s, servings: { type: 'number', description: 'for a brand part: how many of its items or pack servings they had (1 stick = 1); 0 when they gave a weight' } }) },
  }, 'kind=estimate: a food or plate as one portion'),
  edit: obj({ actions: { type: 'array', items: obj({ action: { type: 'string', enum: ['add', 'remove', 'update', 'workout'] }, target: s, name: s,
    grams: { type: 'number', description: 'for add and update: the amount in grams (ml for drinks)' }, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from, minutes: n, effort: s, activity: s }) } },
    "kind=edit: changes to today's list or a workout to log"),
});
// The owner's 30 Dec chat (1.5.65): "880g raw chicken" came as thigh; "Sorry was 880g raw chicken breast" changed the
// numbers but the card kept thigh's name, so the check put thigh's numbers back.  node thigh-breast-check.js [runs]
const context = 'They live in Australia: use the usual portion sizes there. Today: budget 2400 kcal, eaten 655 kcal (Breakfast: "Protein Yogurt Bowl" 295 g 425 kcal), 1745 kcal left. Protein so far 48 g of 160 g. Workouts today: none. Weight 82 kg.\n';
const cases = [
  ['They asked: 880g raw chicken\nYou said: Got it, 880 g of raw chicken. If it was breast, or you\'re only having part of it, tell me and I\'ll change it. [card: Chicken thigh, raw, skinless, 915 kcal, P168 C0 F26]\n', 'Sorry was 880g raw chicken breast', /breast/i, /thigh/i],
  ['They asked: 200g rice\nYou said: Got it, 200 g of cooked white rice. [card: Rice, white, boiled, 260 kcal, P5 C57 F1]\n', 'it was brown rice sorry', /brown/i, /white/i],
  ['They asked: a glass of milk\nYou said: A 250 ml glass of full cream milk. [card: Milk, full cream, 163 kcal, P9 C12 F9]\n', 'was skim', /skim/i, /full/i],
];
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' }), runs = Number(process.argv[2] || 3);
  let spent = 0, bad = 0, total = 0;
  const jobs = [];
  for (let r = 0; r < runs; r++) for (const c of cases) jobs.push((async () => {
    const text = 'You are the assistant inside a cheat-day food diary app called Cheat Days. ' + context + 'The conversation so far:\n' + c[0] + 'They now say: "' + c[1] + '"\n\n' + rules;
    const res = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 8000, messages: [{ role: 'user', content: text }], output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(schema) } } });
    spent += (res.usage.input_tokens * 0.10 + res.usage.output_tokens * 0.50) / 1e6;
    const a = JSON.parse(res.content.filter(b => b.type === 'text').map(b => b.text).pop());
    const names = a.kind === 'edit' ? ((a.edit || {}).actions || []).map(x => x.name) : ((a.estimate || {}).parts || []).map(p => p.name);
    const ok = names.length > 0 && names.every(nm => c[2].test(nm) && !c[3].test(nm));
    total++; if (!ok) bad++;
    console.log((ok ? 'ok  ' : 'BAD ') + a.kind + ' "' + c[1] + '" → ' + (a.kind === 'edit' ? a.edit.actions.map(x => x.action + ' [' + x.target + '] ' + x.name + ' ' + x.grams + ' g ' + Math.round(x.kcal) + ' kcal').join('; ') : names.join(', ')));
  })());
  await Promise.all(jobs);
  console.log('\n' + bad + ' bad of ' + total + ' · about $' + spent.toFixed(3));
})().catch(e => { console.error('FAILED', e.status, (e.error && e.error.error && e.error.error.message) || e.message); process.exit(1); });
