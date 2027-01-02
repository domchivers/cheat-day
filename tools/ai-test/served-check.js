// How dishes come (2 Jan, ServedDishes.swift): which dishes a message names, and typed meals sized with and without the list.
//   node served-check.js names          the matching alone, free
//   node served-check.js logs [runs]    typed meals, each with and without the list (about 1.5 cents a run of them all)
//   node served-check.js photos dir     a meal's photos (1.jpg, 2.jpg...), the quick look first as the app does, with and without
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
const from = { type: 'string', enum: ['label', 'them', 'brand', 'estimate'] };
const schema = obj({
  reply: { type: 'string', description: "What you'd say back, warm. Logging food or a change: one to three sentences. A question or advice: a proper answer (see the rules). Always filled." },
  kind: { type: 'string', enum: ['answer', 'estimate', 'plan', 'edit'] },
  estimate: obj({ name: s, portion_g: n, notes: s, parts: { type: 'array', items: obj({ name: s, grams: n, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from }) } }, 'kind=estimate: a food or plate as one portion'),
  plan: obj({ suggestions: { type: 'array', items: obj({ name: s, amount: s, kcal: n, protein_g: n, carbs_g: n, fat_g: n, why: s }) } }, 'kind=plan: 3 to 5 things for the rest of today'),
  edit: obj({ actions: { type: 'array', items: obj({ action: { type: 'string', enum: ['add', 'remove', 'update', 'workout'] }, target: s, name: s,
    grams: { type: 'number', description: 'for add and update: the amount in grams (ml for drinks)' }, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from, minutes: n, effort: s, activity: s }) } },
    "kind=edit: changes to today's list or a workout to log"),
});
const person = (weeks, weight) => 'They live in Australia. Today: budget 2400 kcal, eaten 655 kcal (Breakfast: "Protein Yogurt Bowl" 295 g 425 kcal; Snacks: "Flat white" 230 ml 230 kcal), 1745 kcal left. Protein so far 48 g of 170 g, carbs 60 g, fat 18 g. Workouts today: none. Weight 82.4 kg.\n'
  + 'Recent days, by meal:\nYesterday (2026-12-20), 2610/2400 kcal: Lunch: "Chicken rice bowl" 520 g 780 kcal; Dinner: "KFC Zinger Stacker box" 1241 kcal\n'
  + weight + weeks
  + 'Today is a Thursday. Their cheat day: Saturday. Their daily calories: 2400 kcal (but Saturday 3250, Sunday 2550), a man, goal weight 78.0 kg, aiming for -0.5 kg a week. The app\'s estimate of what they burn, from their logging and weight: 2780 kcal a day.\n'
  + 'Changes to their calories (the week\'s daily average): 2026-11-09 2620 to 2520 (the weekly check-in).\n';
const flat = 'Their weight, the last 12 weeks, newest first (weekly averages):\nweek of 2026-12-14: 82.4 kg (5 weigh-ins)\nweek of 2026-12-07: 82.5 kg (6 weigh-ins)\nweek of 2026-11-30: 82.3 kg (4 weigh-ins)\nweek of 2026-11-23: 82.6 kg (5 weigh-ins)\nweek of 2026-11-16: 82.9 kg (6 weigh-ins)\nweek of 2026-11-09: 83.4 kg (5 weigh-ins)\nTrend: -0.1 kg a week, trend weight 82.4 kg.\n';
const logged = 'How they\'ve tracked, the last 8 weeks, newest first (averages over the days they logged):\nweek of 2026-12-14: 6 days logged, 2590 kcal a day against 2520, protein 151 g\nweek of 2026-12-07: 7 days logged, 2640 kcal a day against 2520, protein 148 g\nweek of 2026-11-30: 6 days logged, 2700 kcal a day against 2520, protein 139 g\nweek of 2026-11-23: 7 days logged, 2610 kcal a day against 2520, protein 155 g\nweek of 2026-11-16: 6 days logged, 2480 kcal a day against 2520, protein 160 g\nweek of 2026-11-09: 7 days logged, 2450 kcal a day against 2520, protein 158 g\n';
const patchy = 'How they\'ve tracked, the last 8 weeks, newest first (averages over the days they logged):\nweek of 2026-12-14: 3 days logged, 2150 kcal a day against 2520, protein 131 g\nweek of 2026-12-07: 2 days logged, 2080 kcal a day against 2520, protein 120 g\nweek of 2026-11-30: 4 days logged, 2240 kcal a day against 2520, protein 139 g\nweek of 2026-11-23: 3 days logged, 2300 kcal a day against 2520, protein 128 g\n';
// the owner's own week, 22 Dec (1.5.59: "back to what it was" came with no card)
const owner = person(logged, flat).replace('Their daily calories: 2400 kcal (but Saturday 3250, Sunday 2550)', 'Their daily calories: 2525 kcal (but Saturday 3250, Sunday 2675)').replace('2026-11-09 2620 to 2520 (the weekly check-in)', '2026-12-08 2779 to 2650 (the weekly check-in)').replace(/budget 2400 kcal/, 'budget 2525 kcal');
const thursday = person(logged, flat).replace('Their cheat day: Saturday. Their daily calories: 2400 kcal (but Saturday 3250, Sunday 2550)', 'Their cheat day: Thursday. Their daily calories: 2380 kcal (but Thursday 3260)').replace(/budget 2400 kcal/, 'budget 3260 kcal');
const ctx = person(logged, flat);

const sw = fs.readFileSync(path.join(root, 'native/CheatDays/Model/ServedDishes.swift'), 'utf8').replace(/\r/g, '');
const lead = sw.match(/static let lead = "((?:[^"\\]|\\.)*)"/)[1];
const small = new Set(['with', 'and', 'in', 'on', 'of', 'the', 'a', 'style']);
const words = t => (t.toLowerCase().replace(/đ/g, 'd').normalize('NFD').replace(/[\u0300-\u036f]/g, '').match(/[a-z0-9]+/g) || []).map(w => w.length > 3 && /[^s]s$/.test(w) ? w.slice(0, -1) : w);
const all = JSON.parse(fs.readFileSync(path.join(root, 'native/CheatDays/Resources/served-dishes.json'), 'utf8')).map(d => ({ ...d, names: [d.n, ...d.a].map(words) }));
function place(name, said) {
  if (!name.length) return null;
  if (name.length <= 2) { for (let i = 0; i + name.length <= said.length; i++) if (name.every((w, k) => said[i + k] === w)) return name.map((_, k) => i + k); return null; }
  const at = []; for (const w of name) { if (small.has(w)) continue; const i = said.findIndex((x, k) => x === w && !at.includes(k)); if (i < 0) return null; at.push(i); }
  return Math.max(...at) - Math.min(...at) + 1 <= at.length + 2 ? at : null;
}
function named(text, limit = 6) {
  const out = [];
  for (const chunk of text.split(/[,;.\n+&]/)) { const said = words(chunk), hits = [];
    for (const d of all) { let best = []; for (const n of d.names) { const at = place(n, said); if (at && at.length > best.length) best = at; } if (best.length) hits.push([d, best]); }
    const taken = new Set(); hits.sort((a, b) => b[1].length - a[1].length);
    for (const [d, at] of hits) if (!at.some(i => taken.has(i))) { at.forEach(i => taken.add(i)); if (!out.includes(d)) out.push(d); } }
  return out.slice(0, limit);
}
const prompt = t => { const f = named(t); return f.length ? '\n' + lead + '\n' + f.map(d => '- ' + d.n + ': about ' + d.g + ' g: ' + d.parts + '. ' + d.k + ' kcal and ' + d.p + ' g protein with all of it eaten.' + (d.left ? ' Usually left: ' + d.left + '.' : '')).join('\n') + '\n' : ''; };
const NAMES = [['had the spicy beef biang biang noodles', 'Biang biang noodles, spicy beef'], ['Five in One BiangBiang Noodle', 'Biang biang noodles, five in one'], ['biang biang noodles', 'Biangbiang noodles'],
  ['Signature Sliced Beef with Chili Oil, Spiced Eggs', 'Sliced beef in chilli oil'], ['chicken and rice', ''], ['steak and chips', ''], ['rice and chicken curry', ''], ['a bowl of phở bò', 'Pho, beef'], ['pho for lunch', 'Pho, beef'],
  ['tonkotsu ramen and gyoza', 'Ramen, tonkotsu'], ['kimchi', ''], ['chicken biryani and a garlic naan', 'Chicken biryani'], ['2 rougamo', 'Roujiamo'], ['beef noodle soup', ''], ['lamb dumplings in xian style', 'Dumplings in chilli oil and vinegar'],
  ['chicken pad thai', 'Pad thai, chicken'], ['bibimbap with extra egg', 'Bibimbap'], ['toast with butter', ''], ['ayam penyet and rice', 'Ayam penyet'], ['butter chicken with rice', 'Butter chicken'], ['butter, chicken, rice', ''], ['nasi lemak', 'Nasi lemak'],
  ['half a chicken breast', ''], ['protein shake', ''], ['cold chicken', ''], ['cold rice noodle', 'Liangpi'], ['chicken satay skewers', 'Satay, chicken, with peanut sauce'], ['Thai green curry', 'Green curry, chicken'], ['a beef burger', ''], ['salmon and rice', '']];
const LOGS = ['had a spicy beef biang biang noodles', 'lanzhou beef noodle soup for lunch', 'pork roujiamo', 'sliced beef in chili oil', 'had mapo tofu with a bowl of rice', 'malatang for dinner', 'sundubu jjigae and a bowl of rice', 'dolsot bibimbap',
  'gamjatang', 'tonkotsu ramen', 'katsudon', 'lamb rogan josh with a naan', 'masala dosa', 'chole bhature', 'khao soi', 'beef pho, left most of the broth', 'bun thit nuong', 'ayam penyet with rice', 'curry laksa', 'nasi goreng'];
(async () => {
  const mode = process.argv[2] || 'names'; let bad = 0;
  for (const [t, want] of NAMES) { const got = named(t).map(d => d.n); const ok = want ? got.includes(want) && got.length === 1 : !got.length; if (!ok) { bad++; console.log('XX "' + t + '" -> ' + (got.join(' + ') || 'none') + ', wanted ' + (want || 'none')); } }
  console.log((NAMES.length - bad) + '/' + NAMES.length + ' named right'); if (mode === 'names') return;
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' });
  const ledgerFile = path.join(__dirname, 'results', 'ledger.json'), ledger = JSON.parse(fs.readFileSync(ledgerFile, 'utf8')); let spent = 0;
  const idx = k => source.match(new RegExp('\\b' + k + ' *= *"([^"]+)"'))[1];
  const ask = async (model, content, sch) => { const r = await client.messages.create({ model, max_tokens: 8000, messages: [{ role: 'user', content }], output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(sch) } } });
    const c = (r.usage.input_tokens * (model === idx('HAIKU') ? 0.10 : 2) + r.usage.output_tokens * (model === idx('HAIKU') ? 0.50 : 10)) / 1e6; spent += c; ledger.calls++; return JSON.parse(r.content.filter(b => b.type === 'text').map(b => b.text).join('')); };
  const total = a => (a.estimate.parts || []).reduce((t, p) => ({ g: t.g + p.grams, k: t.k + p.kcal, p: t.p + p.protein_g }), { g: 0, k: 0, p: 0 });
  const head = 'You are the assistant inside a cheat-day food diary app called Cheat Days.\n' + rules + '\n';
  if (mode === 'logs') {
    const runs = +process.argv[3] || 2, rows = await Promise.all(LOGS.map(async say => { const on = [], off = []; await Promise.all(Array.from({ length: runs }, async () => {
      const a = await Promise.all([prompt(say), ''].map(g => ask(idx('HAIKU'), head + ctx + 'They now say: "' + say + '"\n' + g, schema)));
      if (a[0].kind === 'estimate') on.push(total(a[0])); if (a[1].kind === 'estimate') off.push(total(a[1]));   /* a question back isn't a size */ })); return { say, on, off }; }));
    const f = x => x.map(t => Math.round(t.k) + '/' + Math.round(t.p)).join('  '), spread = x => (Math.max(...x.map(t => t.k)) - Math.min(...x.map(t => t.k))) / (x.reduce((a, t) => a + t.k, 0) / x.length);
    for (const r of rows) console.log(r.say.padEnd(48) + ' list ' + named(r.say).map(d => d.k + '/' + d.p).join('+').padEnd(9) + ' | with ' + f(r.on) + ' | without ' + f(r.off));
    const mid = k => { const x = rows.filter(r => r.on.length > 1 && r.off.length > 1); return Math.round(x.reduce((a, r) => a + spread(r[k]), 0) / x.length * 100); }; console.log('same meal asked again differs by, on average: with ' + mid('on') + '%, without ' + mid('off') + '%');
  } else {
    const pics = fs.readdirSync(process.argv[3]).filter(x => /\.jpe?g$/i.test(x)).sort().map(x => ({ type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data: fs.readFileSync(path.join(process.argv[3], x)).toString('base64') } }));
    const say = process.argv[4] || 'What I ate and left over', spotAsk = 'Someone logging food in a diary sent these photos and said: "' + say + '". List the foods and drinks you can see, and the shop if they named one or a logo shows. If a photo is a menu or a delivery-app page, list its dishes with the energy shown for each. Say what their message is asking for.';
    const spots = await Promise.all([1, 2, 3].map(() => ask(idx('HAIKU'), [...pics, { type: 'text', text: spotAsk }], obj({ foods: { type: 'array', items: s, description: 'each food or drink you can see, by its everyday name ("croissant", "kabana", "cream cake")' }, shop: s }))));
    for (const x of spots) console.log('quick look: ' + x.foods.join(', ') + ' | ' + x.shop + ' -> ' + (named([say, ...x.foods].join(', ')).map(d => d.n).join(' + ') || 'NO DISH NAMED'));
    const told = process.argv[5] || [say, ...spots[0].foods].join(', ');
    await Promise.all([['with', prompt(told)], ['with', prompt(told)], ['without', ''], ['without', '']].map(async ([k, g]) => { const a = await ask(idx('SONNET'), [{ type: 'text', text: head }, ...pics, { type: 'text', text: ctx + 'They now say: "' + say + '"\n' + g }], schema), t = total(a);
      console.log('\n' + k.toUpperCase() + ' ' + Math.round(t.g) + ' g, ' + Math.round(t.k) + ' kcal, ' + Math.round(t.p) + ' g protein: ' + a.reply + '\n  ' + (a.estimate.parts || []).map(p => p.name + ' ' + p.grams + ' g ' + Math.round(p.kcal) + '/' + Math.round(p.protein_g)).join('; ')); }));
  }
  ledger.spent = +(ledger.spent + spent).toFixed(6); fs.writeFileSync(ledgerFile, JSON.stringify(ledger, null, 1)); console.log('\nThis run: $' + spent.toFixed(3) + '. Test spend so far: $' + ledger.spent.toFixed(2));
})().catch(e => { console.error('FAILED', e.status, (e.error && e.error.error && e.error.error.message) || e.stack); process.exit(1); });
