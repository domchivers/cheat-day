// Are they asking what to order at a kind of place (2 Jan)? CuisineGuide.ask, read from the Swift, on Haiku as the "quick" job.
//   node eat-out-route-check.js [runs]
const fs = require('fs'), path = require('path'), Anthropic = require('@anthropic-ai/sdk').default;
const swift = fs.readFileSync(path.join(__dirname, '../../native/CheatDays/Model/CuisineGuide.swift'), 'utf8');
const at = swift.indexOf('static func ask('), a = swift.indexOf('"""\n', at) + 4, z = swift.indexOf('\n        """', a);
const tmpl = swift.slice(a, z).split('\n').map(l => l.replace(/^ {8}/, '')).join('\n');
const ask = (message, earlier) => { const t = tmpl.replace(/\\\(earlier\.isEmpty[^\n]*?\\n"\)/, () => earlier ? 'The conversation so far:\n' + earlier + '\n' : '').replace('\\(message)', () => message); if (t.includes('\\(')) throw new Error('unfilled ' + t.slice(-300)); return t; };
const schema = { type: 'object', additionalProperties: false, required: ['cuisine'], properties: { cuisine: { type: 'string', enum: ['chinese', 'korean', 'japanese', 'indian', 'thai', 'vietnamese', 'malaysian', 'other', 'none'] } } };
// [cuisine expected ('' = none), message, the chat before it]
const cases = [
  ['korean', 'Going to a Korean BBQ place tonight, what should I order?'], ['chinese', 'At a Sichuan restaurant with friends, what is good here that is high protein?'],
  ['indian', 'Indian tonight, what would you get? Want it to actually taste good not just chicken tikka'], ['chinese', 'Having dim sum tomorrow morning with 4 people, what do I order'],
  ['chinese', 'hotpot tonight!! how do I do it without blowing my calories'], ['chinese', 'Going to a proper Cantonese roast meat place, what do I get'],
  ['indian', 'South Indian for lunch, dosa place. Ideas?'], ['korean', 'Korean fried chicken place tonight, about 1200 kcal to spend'],
  ['vietnamese', 'What should I get at a Vietnamese place thats not pho'], ['japanese', 'Going for Japanese izakaya, want high protein but tasty'],
  ['chinese', 'Lanzhou noodle shop for lunch, what to order'], ['thai', 'Thai with my mum tonight, sharing dishes, what would you pick'],
  ['malaysian', 'Indonesian place for dinner, what should I order'], ['malaysian', 'off to a hawker style Malaysian spot, high protein ideas?'], ['other', 'Lebanese tonight, what would you get'],
  ['none', 'had nasi lemak for lunch'], ['none', 'how many calories in a bowl of pho'],
  ['japanese', 'best thing to get at a ramen shop if i want protein'], ['korean', 'whats good to eat in a korean restaurant besides bbq'],
  ['', 'good Korean places near me in South Yarra?'], ['', 'Gami tonight?'], ['', 'had korean bbq last night, about 300g of beef'],
  ['', 'give me a recipe for butter chicken'], ['', 'how many calories in a masala dosa'], ['', 'thinking nandos for lunch'],
  ['', 'something Korean with chicken to cook for dinner'], ['', 'shared a hotpot with Sam, had loads of beef and noodles'],
  ['', 'everything we ordered, sharing it all, havent eaten yet'], ['', 'chicken curry and rice'],
  ['', 'any nice indian spots around richmond'], ['', 'where should I go for ramen in the city'], ['', 'how do I cook bulgogi at home'], ['', 'had dim sum this morning, about 8 dumplings'], ['', 'White Tomato tonight, what should I order?'],
  ['chinese', 'getting chinese delivered later, whats actually worth ordering'], ['indian', 'curry night with the boys, what should i go for'], ['japanese', 'sushi for lunch, 700 cals'],
  ['', 'what should I have for dinner?'], ['', '2 eggs and toast'], ['', 'my chicken curry from last night, 300g'], ['', "what's the cals on hoyts popcorn?"],
  ['', 'heading to maccas, what should I order'], ['', "I'd like the chicken burger from gami with a shake"], ['', 'We ordered galbi, bulgogi and a pancake. what should I go for'],
  ['chinese', 'something spicier?', 'They: Sichuan place tonight, what should I get?\nYou: Kou shui ji, cold poached chicken in chilli oil, 400 kcal, and mapo doufu, 260 kcal.'],
  ['korean', 'what about the noodles?', 'They: Korean tonight, ideas?\nYou: Galbi, bulgogi and a sundubu jjigae: about 1,040 kcal and 81 g protein.'],
  ['', 'anything spicier?', 'They: Something Korean to cook with chicken?\nYou: Dak galbi: chicken thigh, gochujang, cabbage. Serves 2, 520 kcal each.'],
  ['', 'just had the galbi and half the stew', 'They: Korean tonight, ideas?\nYou: Galbi, bulgogi and a sundubu jjigae: about 1,040 kcal and 81 g protein.'],
  ['', 'thanks!', 'They: Korean tonight, ideas?\nYou: Galbi, bulgogi and a sundubu jjigae: about 1,040 kcal and 81 g protein.']];

(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' });
  const ledgerFile = path.join(__dirname, 'results', 'ledger.json'), runs = Number(process.argv[2] || 3);
  let wrong = 0, spent = 0, slow = 0; const jobs = cases.flatMap((c, i) => Array.from({ length: runs }, () => i)), got = cases.map(() => []);
  for (let k = 0; k < jobs.length; k += 20) await Promise.all(jobs.slice(k, k + 20).map(async i => {
    const t0 = Date.now(), r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 2000, messages: [{ role: 'user', content: ask(cases[i][1], cases[i][2]) }], output_config: { effort: 'low', format: { type: 'json_schema', schema } } });
    slow = Math.max(slow, Date.now() - t0); spent += (r.usage.input_tokens * 0.1 + r.usage.output_tokens * 0.5) / 1e6;
    const c = JSON.parse(r.content.filter(x => x.type === 'text').map(x => x.text).join('')).cuisine, ok = c === (cases[i][0] || 'none'); if (!ok) wrong++; got[i].push((ok ? '' : 'XX:') + c);
  }));
  cases.forEach((c, i) => console.log((c[0] || '-').padEnd(9) + got[i].join(' | ') + '   "' + c[1] + '"' + (c[2] ? '  (after: ' + c[2].slice(6, 40) + '…)' : '')));
  const ledger = JSON.parse(fs.readFileSync(ledgerFile, 'utf8')); ledger.spent = +(ledger.spent + spent).toFixed(6); ledger.calls += jobs.length; fs.writeFileSync(ledgerFile, JSON.stringify(ledger, null, 1));
  console.log((jobs.length - wrong) + '/' + jobs.length + ' right, $' + spent.toFixed(4) + ', slowest ' + slow + ' ms');
})().catch(e => { console.error('FAILED', e.status, e.message); process.exit(1); });
