// The owner's 31 Dec chat (1.5.65): 880 g raw breast, 606 g cooked, 100 g of a scanned marinade mixed in. Shares must be
// one part at the batch's joined rate (159 kcal per 100 g), and "fix the 100g" must never go to Nando's menu.
//   node batch-mix-check.js [runs]
const fs = require('fs'), path = require('path'), Anthropic = require('@anthropic-ai/sdk').default;
const read = f => fs.readFileSync(path.join(__dirname, '../../', f), 'utf8');
const body = read('supabase/functions/ai/index.ts').match(/function claudeSchema\(s: any\): any \{[\s\S]*?\n\}/)[0].replace(/: any/g, '').replace(/ as any/g, '');
const claudeSchema = new Function(`${body}; return claudeSchema;`)();
const n = { type: 'number' }, s = { type: 'string' }, bl = { type: 'boolean' };
const obj = (props, desc = '') => ({ type: 'object', properties: props, required: Object.keys(props), ...(desc ? { description: desc } : {}) });
const arr = (items) => ({ type: 'array', items });
const swift = read('native/CheatDays/Model/Assistant.swift'), take = read('native/CheatDays/Model/Takeaway.swift');
const block = (src, fn) => src.match(new RegExp('static func ' + fn + '\\([^\\n]*\\n\\s*"""\\n([\\s\\S]*?)\\n\\s*"""'))[1].split('\n').map(l => l.trim()).join('\n');
const fill = (t, pairs) => { for (const [a, b] of pairs) { if (!t.includes(a)) throw new Error('not in the Swift: ' + a); t = t.replace(a, () => b); } if (t.includes('\\(')) throw new Error('left unfilled: ' + t.slice(t.indexOf('\\('), t.indexOf('\\(') + 60)); return t.replace(/\\"/g, '"').replace(/\\n/g, '\n'); };
const routeAsk = (m, earlier) => fill(block(take, 'routeAsk'), [['\\(photo.isEmpty ? "" : ", with a photo of \\(photo)")', ''], ['\\(photo.isEmpty ? "" : " With a photo of a menu or delivery-app page, naming a dish on it for a meal (\\"this burger for dinner\\") is choose, unless they say they had or ate it.")', ''], ['\\(earlier.isEmpty ? "" : "The conversation so far:\\n\\(earlier)\\n")', earlier ? `The conversation so far:\n${earlier}\n` : ''], ['\\(message)', m]]);
const routeSchema = obj({ intent: { type: 'string', enum: ['choose', 'find', 'log', 'other'] }, restaurant: s, area: s, want: arr(s), avoid: arr(s), seen: arr(obj({ name: s, kj: n })), kcal: n, protein: n, lookup: bl, back: bl,
  meal: { type: 'string', enum: ['Breakfast', 'Lunch', 'Dinner', 'Snacks', ''] }, table: bl });
const amounts = read('native/CheatDays/Model/Sanity.swift').match(/static let amounts = "([^"]*)"/)[1];
const rules = swift.match(/static let rules = """\n([\s\S]*?)\n\s*"""/)[1].split('\n').map(l => l.trim()).join('\n').replace('\\(Sanity.amounts)', amounts);
const from = { type: 'string', enum: ['label', 'them', 'brand', 'estimate'] };
const schema = obj({ reply: s, kind: { type: 'string', enum: ['answer', 'estimate', 'edit'] },
  estimate: obj({ name: s, portion_g: n, parts: arr(obj({ name: s, grams: n, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from })) }, 'kind=estimate: a food or plate as one portion'),
  edit: obj({ actions: arr(obj({ action: { type: 'string', enum: ['add', 'remove', 'update'] }, target: s, name: s, grams: n, kcal: n, protein_g: n, carbs_g: n, fat_g: n, numbers_from: from })) }, "kind=edit: changes to today's list") });
const base = 'They live in Australia: use the usual portion sizes there. Today: budget 2350 kcal, eaten 640 kcal, 1710 kcal left. Protein so far 40 g of 160 g. Workouts today: none. Weight 82 kg.\nRaw meat and fish per 100 g raw: chicken breast 98 kcal, 22.5 g protein, 0.8 g fat; chicken thigh 104 kcal, 19.1 g protein, 3 g fat.\n';
const start = 'They said: 880g raw chicken breast\nYou: Got it, 880 g of raw chicken breast: 862 kcal, 198 g protein. Send the cooked weight and I\'ll work out the share.\nThey said: 606g cooked weight\nYou: Got it, 606 g cooked. The whole 880 g of raw breast comes to about 862 kcal and 198 g protein. Tell me how many grams of the 606 g you had.\nThey said: Added 100g of the marinade to it [scanned: Nando\'s Quick Marinade, per 100 g: 100 kcal, protein 1.7 g, carbs 10.1 g, fat 5.5 g]\nYou: Got it, 100 g of Nando\'s Quick Marinade, off the pack\'s label. [card: Nando\'s Quick Marinade 100 g 100 kcal P1.7 C10.1 F5.5, label]\n';
const later = start + 'They said: Then I had 150g from its total weight\nYou: Got it, 150 g of the 606 g cooked batch with its share of the marinade. [card: Nando\'s marinated chicken breast, cooked 150 g 238 kcal P49.4 C2.5 F3.1, them]\nThey said: 140g for lunch today\nYou: Got it, 140 g of the batch. [card: Nando\'s marinated chicken breast, cooked 140 g 222 kcal P46.1 C2.3 F2.9, them]\n';
const wrong = later + 'They said: 100g as well\nYou: Got it, 100 g more of the batch. [card: Nando\'s marinated chicken breast, cooked 100 g 100 kcal P1.7 C10.1 F5.5, label]\n';
const chats = [['Then I had 150g from its total weight', start, 238, 150], ['100g as well', later, 159, 100], ['No fix the 100g cause the 140g is is right', wrong, 159, 100], ['Compare to the 140g', wrong, 159, 100]];
const routes = [['No fix the 100g cause the 140g is is right', wrong], ['Compare to the 140g', wrong], ['100g for lunch', wrong], ['Wrong again', wrong], ['thinking Nando\'s for dinner tomorrow, what should I get', '']];
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' });
  const runs = Number(process.argv[2]) || 2; let spent = 0, bad = 0, total = 0;
  const haiku = async (text, sch) => { const r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 8000, messages: [{ role: 'user', content: text }], output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(sch) } } });
    spent += (r.usage.input_tokens * 0.10 + r.usage.output_tokens * 0.50) / 1e6; return JSON.parse(r.content.filter(b => b.type === 'text').map(b => b.text).join('')); };
  for (let i = 0; i < runs; i++) {
    for (const [m, e] of routes) { const a = await haiku(routeAsk(m, e), routeSchema); total++; const want = /thinking/.test(m) ? a.intent === 'choose' : (a.intent !== 'choose' && a.intent !== 'find' && !a.lookup);
      if (!want) bad++; console.log((want ? '✓' : '✗') + ' route "' + m + '" → ' + a.intent + (a.restaurant ? ' [' + a.restaurant + ']' : '') + (a.lookup ? ' lookup' : '')); }
    for (const [m, e, kcal, g] of chats) { const a = await haiku('You are the assistant inside a cheat-day food diary app called Cheat Days. ' + base + 'The conversation so far:\n' + e + 'They now say: "' + m + '"\n\n' + rules, schema); total++;
      const parts = a.kind === 'estimate' ? a.estimate.parts : a.kind === 'edit' ? a.edit.actions : [];
      const k = parts.reduce((t, p) => t + p.kcal, 0), gr = parts.reduce((t, p) => t + p.grams, 0);
      const good = parts.length === 1 && Math.abs(k - kcal) <= 4 && Math.abs(gr - g) < 1; if (!good) bad++;
      console.log((good ? '✓' : '✗') + ' chat "' + m + '" → ' + a.kind + ': ' + parts.map(p => p.name + ' ' + p.grams + ' g ' + Math.round(p.kcal) + ' kcal P' + p.protein_g).join('; ') + (good ? '' : '\n     ' + a.reply)); }
  }
  console.log('\n' + bad + ' wrong of ' + total + '. This run: $' + spent.toFixed(3));
})().catch(e => { console.error('FAILED', e.status, e.message); process.exit(1); });
