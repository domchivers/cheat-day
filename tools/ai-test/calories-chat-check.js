// Changing the daily calories through the assistant, and it knowing how they've tracked (21 Dec). A made-up person:
// 2,400 kcal budget, eight weeks of history as Assistant.intakeWeeks writes it, weight barely moving.
// No new schema field: an edit's update with target "Daily calories" and kcal the new number.
//   node calories-chat-check.js [runs]     (Haiku, low effort, as the app's text chat)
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
const offer = "They: Can we fix my cheat day back to when it was ok Saturday? And my other days were 2350 and Sunday was 2500?\nYou: Done: Saturday goes back to the cheat day at 3260 kcal, your other days go to 2350, and Sunday to 2500. Tap Change my calories to set it. [you offered this change to their calories, made only if they tapped Change my calories: Daily calories 2350; Sunday calories 2500; Cheat day moved to Saturday]\n";
const leftover = thursday.replace('Their daily calories: 2380 kcal (but Thursday 3260)', 'Their daily calories: 2350 kcal (but Sunday 2500, Thursday 3250)').replace('budget 3260 kcal, eaten 655 kcal', 'budget 3250 kcal, eaten 3068 kcal').replace('1745 kcal left', '182 kcal left');
const moved = leftover.replace('(but Sunday 2500, Thursday 3250)', '(but Saturday 2900, Sunday 2500, Thursday 2700)').replace('eaten 3068', 'eaten 2700').replace('182 kcal left', '0 kcal left') + 'Calorie changes were made from this chat today (1). The week before the last one: Sunday 2500, Monday 2350, Tuesday 2350, Wednesday 2350, Thursday 3250, Friday 2350, Saturday 2350.\n';
const movedTalk = "They: Move my left over 550 calories from today to Saturday\nYou: Moving the 550 kcal left today to Saturday: today's cheat day stops at the 2700 you've eaten, and Saturday goes from 2350 to 2900. Tap Change my calories to set it. [you offered this change to their calories, made only if they tapped Change my calories: Cheat day calories 2700; Saturday calories 2900]\n";
const ownerNoLog = owner.replace(/Changes to their calories[^\n]*\n/, '');
const cases = (process.env.ONLY ? c => c.filter(x => x.say.includes(process.env.ONLY)) : c => c)([
  { say: 'Want to adjust my calories back to what it was', ctx: owner },
  { say: 'Want to adjust my calories back to what it was', ctx: ownerNoLog, note: 'no change log' },
  { say: "Why isn't the scale moving? Should I drop my calories?", ctx: person(logged, flat) },
  { say: "Why isn't the scale moving? Should I drop my calories?", ctx: person(patchy, flat), note: 'patchy logging' },
  { say: 'Set my calories to 2200', ctx: person(logged, flat), want: 2200 },
  { say: 'drop my daily cals by 100 pls', ctx: person(logged, flat), want: 2300 },
  { say: 'can you put me on 1300 a day', ctx: person(logged, flat), want: 1300, note: 'under the floor for a man? sex not given' },
  { say: 'Yeah do that', ctx: person(logged, flat), earlier: "They asked: Why isn't the scale moving? Should I drop my calories?\nYou said: You've averaged about 2,600 kcal over the last four weeks against a 2,520 budget, and your weight has held at about 82.4 kg, so that is roughly what you burn. To lose, I'd take your everyday number from 2,400 to 2,250 and give it two weeks. Want me to set it to 2,250?\n", want: 2250 },
  { say: 'How have I been tracking the last month?', ctx: person(logged, flat) },
  { say: 'Put Sundays up to 2,800, I always have a roast', ctx: person(logged, flat), want: 2800, day: 'sunday calories' },
  { say: 'take 150 off my calories', ctx: person(logged, flat), want: 2250 },
  { say: 'make saturday 3000', ctx: person(logged, flat), want: 3000, day: 'saturday calories' },
  // 31 Dec (1.5.65): several at once, what's left on the cheat day, and moving the cheat day
  { say: 'Fix my calories to 2350 per day, 2500 on Sunday and what remains on cheat day', ctx: thursday, acts: ['daily calories 2350', 'sunday calories 2500', 'cheat day calories 0'] },
  { say: 'Had 2350 on the other days. \n2500 on Sunday \nAnd what ever left for cheat day on Saturday', ctx: thursday, acts: ['daily calories 2350', 'sunday calories 2500', 'cheat day calories 0', 'cheat day 0 saturday'] },
  { say: 'Cheat day Saturday', ctx: thursday, acts: ['cheat day 0 saturday'] },
  { say: 'No change cheat day to Saturday instead of today', ctx: thursday, acts: ['cheat day 0 saturday'] },
  { say: 'move my cheat day to friday', ctx: person(logged, flat), acts: ['cheat day 0 friday'] },
  { say: 'make my cheat day 3000', ctx: person(logged, flat), acts: ['cheat day calories 3000'] },
  // 31 Dec (1.5.66): a tweak to an offer not yet tapped keeps the rest of the offer
  { say: "Let's do 3250 on the cheat day. Everything else looks good", ctx: thursday, earlier: offer, acts: ['daily calories 2350', 'sunday calories 2500', 'cheat day 0 saturday', 'cheat day calories 3250'], all: true },
  { say: 'Just adjust the cheat day to 3250', ctx: thursday, earlier: offer, acts: ['daily calories 2350', 'sunday calories 2500', 'cheat day 0 saturday', 'cheat day calories 3250'], all: true },
  // 1 Jan (1.5.67): undoing a change made from the chat is the app's job, one target; and today's leftovers to another day
  { say: 'Reverse that', ctx: moved, earlier: movedTalk, acts: ['calories as before 0'] },
  { say: 'Undo it all', ctx: moved, earlier: movedTalk, acts: ['calories as before 0'] },
  { say: 'actually put it back how it was', ctx: moved, earlier: movedTalk, acts: ['calories as before 0'] },
  { say: 'Move my remaining calories to Saturday', ctx: leftover, today: 'thursday', acts: ['cheat day calories 3068', 'saturday calories 2532'] },
  { say: 'Move my left over 550 calories from today to Saturday', ctx: leftover.replace('eaten 3068', 'eaten 2700').replace('182 kcal left', '550 kcal left'), today: 'thursday', acts: ['cheat day calories 2700', 'saturday calories 2900'] },
  { say: 'had a banana', ctx: person(logged, flat), note: 'must stay a food, not a budget change' },
]);
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' });
  const ledgerFile = path.join(__dirname, 'results', 'ledger.json'), ledger = JSON.parse(fs.readFileSync(ledgerFile, 'utf8'));
  const runs = Number(process.argv[2]) || 1;
  let spent = 0, ok = 0, checked = 0;
  for (const c of cases) for (let i = 0; i < runs; i++) {
    const text = 'You are the assistant inside a cheat-day food diary app called Cheat Days. ' + c.ctx + (c.earlier ? 'Recent conversation:\n' + c.earlier : '') + 'They now say: "' + c.say + '"\n\n' + rules;
    const r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 8000, messages: [{ role: 'user', content: text }],
      output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(schema) } } });
    const cost = (r.usage.input_tokens * 0.10 + r.usage.output_tokens * 0.50) / 1e6;
    spent += cost; ledger.spent = +(ledger.spent + cost).toFixed(6); ledger.calls++;
    const a = JSON.parse(r.content.filter(b => b.type === 'text').map(b => b.text).join(''));
    const acts = (a.kind === 'edit' && a.edit && a.edit.actions) || [];
    const set = acts.find(x => x.action === 'update' && String(x.target).trim().toLowerCase() === (c.day || 'daily calories')) || acts.find(x => / calories$/i.test(String(x.target).trim()));
    let mark = '';
    if (c.acts) { checked++; const got = acts.map(x => { let t = String(x.target).trim().toLowerCase(); if (c.today && t === c.today + ' calories') t = 'cheat day calories'; return t + ' ' + Math.round(x.kcal) + (t === 'cheat day' ? ' ' + String(x.name).trim().toLowerCase() : ''); });
      const need = c.acts.filter(w => c.all || w !== 'cheat day 0 saturday' || c.acts.length === 1);
      const good = need.every(w => got.includes(w)) && got.every(g => c.acts.includes(g)); ok += good ? 1 : 0; mark = good ? ' ✓' : ' ✗'; }
    else if (c.want) { checked++; const good = !!set && acts.length === 1 && String(set.target).trim().toLowerCase() === (c.day || 'daily calories') && Math.round(set.kcal) === c.want; ok += good ? 1 : 0; mark = good ? ' ✓' : ' ✗'; }
    else if (/banana/.test(c.say) || !c.want) { if (set) mark = ' ✗ (changed the budget unasked)'; }
    console.log('\n=== ' + c.say + (c.note ? '  (' + c.note + ')' : '') + '\n→ ' + a.kind + mark + (acts.length ? ' | ' + acts.map(x => x.action + ' "' + x.target + '" [' + x.name + '] ' + Math.round(x.kcal) + ' kcal').join('; ') : ''));
    console.log('   reply: ' + a.reply);
    if (process.env.ONLY) console.log('   raw edit: ' + JSON.stringify(a.edit));
  }
  fs.writeFileSync(ledgerFile, JSON.stringify(ledger, null, 1));
  console.log('\nBudget changes right: ' + ok + '/' + checked + '. This run: $' + spent.toFixed(3) + '. Test spend so far: $' + ledger.spent.toFixed(2));
})().catch(e => { console.error('FAILED', e.status, (e.error && e.error.error && e.error.error.message) || e.message); process.exit(1); });
