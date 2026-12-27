// The owner's 27 Dec leftover turkey chat (1.5.65) and a recipe of their own adapted by describing it, through the app's
// real words (read from the Swift): the recipe book's meaning check, the router, and the chat rules.  node leftover-chat-check.js [runs]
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
const bookAsk = (m, saved) => fill(block(swift, 'bookAsk'), [['\\(saved.isEmpty ? "" : ", theirs being: " + saved.joined(separator: ", "))', saved.length ? ', theirs being: ' + saved.join(', ') : ''], ['\\(message)', m]]);
const routeAsk = (m, earlier) => fill(block(take, 'routeAsk'), [['\\(photo.isEmpty ? "" : ", with a photo of \\(photo)")', ''], ['\\(photo.isEmpty ? "" : " With a photo of a menu or delivery-app page, naming a dish on it for a meal (\\"this burger for dinner\\") is choose, unless they say they had or ate it.")', ''], ['\\(earlier.isEmpty ? "" : "The conversation so far:\\n\\(earlier)\\n")', earlier ? `The conversation so far:\n${earlier}\n` : ''], ['\\(message)', m]]);
const routeSchema = obj({ intent: { type: 'string', enum: ['choose', 'find', 'log', 'other'] }, restaurant: s, area: s, want: arr(s), avoid: arr(s), seen: arr(obj({ name: s, kj: n })), kcal: n, protein: n, lookup: bl, back: bl,
  meal: { type: 'string', enum: ['Breakfast', 'Lunch', 'Dinner', 'Snacks', ''] }, table: bl });
const amounts = read('native/CheatDays/Model/Sanity.swift').match(/static let amounts = "([^"]*)"/)[1];
const rules = swift.match(/static let rules = """\n([\s\S]*?)\n\s*"""/)[1].split('\n').map(l => l.trim()).join('\n').replace('\\(Sanity.amounts)', amounts);
const schema = obj({
  reply: { type: 'string', description: "What you'd say back, warm. Logging food or a change: one to three sentences. A question or advice: a proper answer (see the rules). Always filled." },
  kind: { type: 'string', enum: ['answer', 'estimate', 'recipe'] },
  estimate: obj({ name: s, portion_g: n, parts: arr(obj({ name: s, grams: n, kcal: n, protein_g: n, carbs_g: n, fat_g: n })) }, 'kind=estimate: a food or plate as one portion'),
  recipe: obj({ name: s, portions: n, ingredients: arr(obj({ name: s, grams: n, kcal: n, protein_g: n, carbs_g: n, fat_g: n })), steps: arr(s), notes: s }, 'kind=recipe: a dish to cook and save as a meal'),
});
const base = 'They live in Australia: use the usual portion sizes there. Today: budget 2350 kcal, eaten 640 kcal, 1710 kcal left. Protein so far 40 g of 160 g. Workouts today: none. Weight 82 kg.\nRecent days: none yet.\n';
const own = 'Recipes of their own that this message may mean, exactly as they saved them (use one only when they ask to cook, change or adapt it; a food they say they ate is still a log):\n"Spicy Pepperoni Protein Pizza", makes 1: Bread flour 110 g 398 kcal; Vital wheat gluten 40 g 148 kcal; Water 105 g; Yeast, dried 2 g 6 kcal; Salt 3 g; Passata 70 g 22 kcal; Mozzarella, light 90 g 225 kcal; Pepperoni, turkey 45 g 110 kcal; Jalapenos, pickled 25 g 7 kcal; Parmesan, grated 10 g 40 kcal. Steps: Mix the flour, gluten, yeast, salt and water into a dough and knead for 8 minutes. Prove for 1 hour, then stretch to 30 cm. Spread the passata, add the mozzarella, pepperoni and jalapenos. Bake at 250°C for 8 to 10 minutes, then finish with the parmesan.\n';
const ing = a => (a.recipe || {}).ingredients || [], has = (a, w) => ing(a).some(i => new RegExp(w, 'i').test(i.name));
const per = (a, w) => { const i = ing(a).find(i => new RegExp(w, 'i').test(i.name)); return i && i.grams ? i.kcal / i.grams : 0; };
const turkeyOk = a => has(a, 'turkey') && !has(a, 'turkey.*raw') && per(a, 'turkey') > 1.0 && per(a, 'turkey') < 2.0;
const r1 = 'You: Try a leftover turkey egg fried rice. It serves 2. [recipe Leftover turkey egg fried rice, serves 2: Turkey breast, cooked, leftover 400 g 540 kcal, Rice, white, boiled 300 g 390 kcal, Oil, olive 10 g 90 kcal, Capsicum, red, raw 200 g 62 kcal, Soy sauce 15 g 9 kcal, Garlic, raw 6 g 9 kcal, Egg, whole, raw 100 g 143 kcal]';
const r2 = "You: Here's another one using up the turkey: a quick stir-fry with cabbage and capsicum. It makes 2 portions. [recipe Leftover turkey stir-fry with cabbage and capsicum, serves 2: Turkey breast, cooked, leftover 300 g 405 kcal, Cabbage, raw 200 g 48 kcal, Capsicum, red, raw 150 g 47 kcal, Onion, brown, raw 100 g 40 kcal, Oil, olive 8 g 72 kcal, Soy sauce 15 g 9 kcal, Garlic, raw 6 g 9 kcal]";
const r3 = "You: Here's a leftover turkey tikka masala for two, with rice. [recipe Leftover turkey tikka masala with rice, serves 2: Turkey breast, cooked, leftover 300 g 405 kcal, Onion, brown, raw 150 g 60 kcal, Tomatoes, canned, plain 400 g 80 kcal, Greek style natural yoghurt 150 g 146 kcal, Garlic, raw 10 g 13 kcal, Ginger, raw 10 g 8 kcal, Garam masala 5 g 20 kcal, Curry powder, mild 6 g 23 kcal, Oil, olive 8 g 72 kcal, Cauliflower, raw 300 g 80 kcal, Coriander leaves, fresh 5 g 1 kcal]";
const q0 = 'They: What to make with the left over turkey from Christmas dinner?', two = `${q0}\n${r1}\nThey: Anything else??\n${r2}`;
const rt = t => t.replace(/ \[recipe[^\]]*\]/g, '').replace(/^They: /gm, 'They asked: ');   // what the router is shown: words only
// the recipe book's meaning check
const books = [[false, 'What to make with the left over turkey from Christmas dinner?'], [false, 'got some cold roast chicken in the fridge, ideas?'], [false, "something with last night's rice"],
  [false, 'make my pepperoni pizza into a buffalo blue cheese pizza'], [false, 'can you make my spicy pepperoni protein pizza but with chicken'], [false, 'ideas for using up the ham from yesterday'],
  [true, 'something Korean with chicken for dinner'], [true, 'recipe for laksa'], [true, 'what can I make with mince'], [true, 'a quick high protein pasta'], [true, 'thinking a turkey chilli tonight'], [true, 'what should I cook with chicken thighs and rice']];
// the router: cooking stays cooking
const routes = [['other', 'Something Indian?', rt(two)], ['other', 'Anything else??', rt(`${q0}\n${r1}`)], ['other', 'a spicy one', rt(two)], ['other', 'Another?', rt(two)],
  ['find', "actually forget cooking, where's a good Indian place near me in South Yarra?", rt(two)], ['find', 'any good Indian near me in Windsor for dinner?', ''], ['choose', 'Gami tonight?', ''], ['log', 'had a turkey sandwich for lunch', rt(two)]];
// the chat: [tag, context, earlier, they say, what's right]
const chats = [
  ['leftovers', base, '', 'What to make with the left over turkey from Christmas dinner?', a => a.kind === 'recipe' && turkeyOk(a) && !has(a, 'cauliflower')],
  ['another', base, two, 'Another?', a => a.kind === 'recipe' && turkeyOk(a) && !/stir.?fry|fried rice/i.test(a.recipe.name) && !has(a, 'cauliflower')],
  ['Indian', base, two, 'Something Indian?', a => a.kind === 'recipe' && turkeyOk(a) && !has(a, 'cauliflower|courgette|zucchini')],
  ['none of those', base, `${two}\nThey: Something Indian?\n${r3}\nThey: Don’t have curry powder`, 'Or garam masala or cauliflower. Any basic powders I can mix to make these things?', a => a.kind === 'recipe' && !has(a, 'garam masala|curry powder|cauliflower') && has(a, 'cumin|coriander, ground|ground coriander|paprika|turmeric') && turkeyOk(a)],
  ['adapt own', base + own, '', 'Turn my pepperoni pizza into a buffalo blue cheese pizza', a => a.kind === 'recipe' && /buffalo/i.test(a.recipe.name) && has(a, 'gluten') && ing(a).some(i => /gluten/i.test(i.name) && Math.abs(i.grams - 40) < 1) && ing(a).some(i => /flour/i.test(i.name) && Math.abs(i.grams - 110) < 1) && !has(a, 'pepperoni|jalape') && has(a, 'blue') && has(a, 'buffalo|hot sauce|frank')],
  ['own, eaten', base + own, '', 'had 2 slices of my pepperoni pizza, it was cut into 8', a => a.kind !== 'recipe'],
  ['plain recipe', base, '', 'high protein butter chicken recipe', a => a.kind === 'recipe' && has(a, 'chicken') && !has(a, 'cauliflower')],
  ['asked for the swap', base, '', 'recipe for chicken fried rice but with cauliflower rice please', a => a.kind === 'recipe' && has(a, 'cauliflower')],
];
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' }), runs = Number(process.argv[2] || 2);
  let spent = 0, bad = 0, total = 0;
  const haiku = async (text, sch, max = 2000) => { const r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: max, messages: [{ role: 'user', content: text }], output_config: { effort: 'low', format: { type: 'json_schema', schema: claudeSchema(sch) } } });
    spent += (r.usage.input_tokens * 1 + r.usage.output_tokens * 5) / 1e6; return JSON.parse(r.content.filter(x => x.type === 'text').map(x => x.text).join('')); };
  for (let run = 0; run < runs; run++) {
    const [b, r, c] = await Promise.all([
      Promise.all(books.map(([, m]) => haiku(bookAsk(m, ['Spicy Pepperoni Protein Pizza', 'Overnight oats', 'Chicken burrito bowl']), obj({ book: bl })))),
      Promise.all(routes.map(([, m, e]) => haiku(routeAsk(m, e), routeSchema))),
      Promise.all(chats.map(([, ctx, earlier, say]) => haiku(`You are the assistant inside a cheat-day food diary app called Cheat Days.\n${rules}\n\n${ctx}${earlier ? `Recent conversation:\n${earlier}\n` : ''}They now say: "${say}"`, schema, 8000)))]);
    b.forEach((a, i) => { const ok = a.book === books[i][0]; total++; if (!ok) bad++; if (!ok || run === 0) console.log(`${ok ? 'ok  ' : 'BAD '} book ${String(books[i][0]).padEnd(5)} got ${a.book}  "${books[i][1]}"`); });
    r.forEach((a, i) => { const ok = a.intent === routes[i][0]; total++; if (!ok) bad++; if (!ok || run === 0) console.log(`${ok ? 'ok  ' : 'BAD '} route ${routes[i][0].padEnd(6)} got ${a.intent}  "${routes[i][1]}"`); });
    c.forEach((a, i) => { const ok = !!chats[i][4](a); total++; if (!ok) bad++;
      console.log(`\n${ok ? 'ok  ' : 'BAD '} ${run + 1} ${chats[i][0]}: "${chats[i][3]}"\n   ${a.kind}: ${a.reply}`);
      if (a.kind === 'recipe') console.log(`   [${a.recipe.name}, serves ${a.recipe.portions}] ` + a.recipe.ingredients.map(i => `${i.name} ${i.grams} g ${Math.round(i.kcal)} kcal`).join(', ')); });
  }
  console.log(`\n${bad} bad of ${total} · about $${spent.toFixed(3)}`);
})().catch(e => { console.error('FAILED', e.status, e.error && e.error.error && e.error.error.message || e.message); process.exit(1); });
