// Eating out at real cuisines (2 Jan): what the text chat says when asked what to order. Read by eye.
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
const guides = JSON.parse(fs.readFileSync(path.join(root, 'native/CheatDays/Resources/cuisine-guide.json'), 'utf8'));
// CuisineGuide.lead, from the Swift; the router's reading of each is eat-out-route-check.js. NOGUIDE=1 leaves the guides out
const lead = fs.readFileSync(path.join(root, 'native/CheatDays/Model/CuisineGuide.swift'), 'utf8').match(/static let lead = "([^"]*)"/)[1].replace(/\\n/g, '\n');
const shape = fs.readFileSync(path.join(root, 'native/CheatDays/Model/CuisineGuide.swift'), 'utf8').match(/static let shape = "([^"]*)"/)[1];
const cases = [
  ['korean', 'Going to a Korean BBQ place tonight, what should I order?'], ['chinese', 'At a Sichuan restaurant with friends, what is good here that is high protein?'],
  ['indian', 'Indian tonight, what would you get? Want it to actually taste good not just chicken tikka'], ['chinese', 'Having dim sum tomorrow morning with 4 people, what do I order'],
  ['chinese', 'hotpot tonight!! how do I do it without blowing my calories'], ['chinese', 'Going to a proper Cantonese roast meat place, what do I get'],
  ['indian', 'South Indian for lunch, dosa place. Ideas?'], ['korean', 'Korean fried chicken place tonight, about 1200 kcal to spend'],
  ['japanese', 'Going for Japanese izakaya, want high protein but tasty'], ['chinese', 'Lanzhou noodle shop for lunch, what to order'],
  ['japanese', 'best thing to get at a ramen shop if i want protein'], ['korean', 'whats good to eat in a korean restaurant besides bbq'],
  ['vietnamese', 'What should I get at a Vietnamese place thats not pho'], ['thai', 'Thai with my mum tonight, sharing dishes, what would you pick'],
  ['malaysian', 'Indonesian place for dinner, high protein but tasty'], ['chinese', 'xian noodle place tonight, got 1900 kcal and 140 protein left'],
].map(([cuisine, say]) => ({ cuisine, say, ctx })).slice(Number(process.env.FROM) || 0);
// words the rule rules out
const scold = /\b(skip(?! nothing)|avoid|go easy|another night|in moderation|steer clear|leave the|costs the most|costliest)\b[^.\n]{0,60}/gi;
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' });
  const ledgerFile = path.join(__dirname, 'results', 'ledger.json'), ledger = JSON.parse(fs.readFileSync(ledgerFile, 'utf8'));
  const runs = Number(process.argv[2]) || 1;
  let spent = 0, ok = 0, checked = 0;
  const jobs = cases.flatMap(c => Array.from({ length: runs }, () => c)), out = []; let scolds = 0, thin = 0;
  const one = async (c, k) => {
    const g = process.env.NOGUIDE ? '' : '\n' + (guides[c.cuisine] ? lead + guides[c.cuisine] + '\n' : '') + shape;
    const text = 'You are the assistant inside a cheat-day food diary app called Cheat Days. ' + c.ctx + 'They now say: "' + c.say + '"\n\n' + rules + g;
    const r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 8000, messages: [{ role: 'user', content: text }],
      output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(schema) } } });
    const cost = (r.usage.input_tokens * 0.10 + r.usage.output_tokens * 0.50) / 1e6;
    spent += cost; ledger.spent = +(ledger.spent + cost).toFixed(6); ledger.calls++;
    const a = JSON.parse(r.content.filter(b => b.type === 'text').map(b => b.text).join(''));
    const hits = a.reply.match(scold) || []; scolds += hits.length ? 1 : 0; const bare = (a.reply.match(/kcal/g) || []).length < 3; thin += bare ? 1 : 0; out[k] = (bare ? '\n[NO NUMBERS]' : '') + ('\n=== ' + c.say + '\n→ ' + a.kind + (a.kind==='plan' ? ' | ' + a.plan.suggestions.map(x=>x.name+' ('+x.amount+') '+Math.round(x.kcal)+' kcal P'+Math.round(x.protein_g)).join('; ') : '') + (hits.length ? '  !! ' + hits.join(' / ') : '') + '\n   reply: ' + a.reply);
  };
  for (let k = 0; k < jobs.length; k += 7) await Promise.all(jobs.slice(k, k + 7).map((c, d) => one(c, k + d)));
  console.log(out.join('\n') + '\n\nTold them off in ' + scolds + '/' + jobs.length + ', without numbers ' + thin);
  fs.writeFileSync(ledgerFile, JSON.stringify(ledger, null, 1));
  console.log('\nThis run: $' + spent.toFixed(3) + '. Test spend so far: $' + ledger.spent.toFixed(2));
})().catch(e => { console.error('FAILED', e.status, (e.error && e.error.error && e.error.error.message) || e.message); process.exit(1); });
