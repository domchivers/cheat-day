// Comparing places, or asking what a menu has (2 Jan)? Takeaway.talkAsk, read from the Swift, on Haiku as the "quick" job.  node menu-talk-check.js [runs]
const fs = require('fs'), path = require('path'), Anthropic = require('@anthropic-ai/sdk').default;
const swift = fs.readFileSync(path.join(__dirname, '../../native/CheatDays/Model/MenuLinks.swift'), 'utf8');
const at = swift.indexOf('static func talkAsk('), a = swift.indexOf('"""\n', at) + 4, z = swift.indexOf('\n        """', a);
const tmpl = swift.slice(a, z).split('\n').map(l => l.replace(/^ {8}/, '')).join('\n');
const ask = (m, e) => { const t = tmpl.replace(/\\\(earlier\.isEmpty[^\n]*?\\n"\)/, () => e ? 'The conversation so far:\n' + e + '\n' : '').replace('\\(message)', () => m); if (t.includes('\\(')) throw new Error('unfilled ' + t.slice(-300)); return t; };
const S = { type: 'string' }, schema = { type: 'object', additionalProperties: false, required: ['kind', 'places', 'dishes', 'with'], properties: { kind: { type: 'string', enum: ['compare', 'options', 'none'] }, places: { type: 'array', items: S }, dishes: S, with: { type: 'array', items: S } } };
const biang = 'They asked: Biang! Biang! Swanston Street (a link to its DoorDash page) 1900 and 140 g left\nYou suggested from Biang! Biang! Swanston Street: BiangBiang Noodle with Spicy Beef + Signature Sliced Beef', ria = 'They asked: Almost 2k left, RIA Ayam Penyet (a link to its DoorDash page)\nYou suggested from RIA Ayam Penyet: Ayam Penyet + Sate Ayam', gami = 'They asked: gami tonight?\nYou suggested from Gami: Chicken Burger + Original tenders';
// [kind, message, the chat before it, places expected, with expected]
const cases = [
  ['compare', 'Almost 2k kcal left and 145g protein. To hit, thinking ordering from here RIA Ayam Penyet (a link to its DoorDash page) Or Lanzhou lamian?', '', 2],
  ['compare', 'Biang! Biang! Swanston Street (a link to its DoorDash page) Or here', ria, 2], ['compare', "Or this Sparrow's Philly Cheesesteaks (a link to its DoorDash page)", biang, 2],
  ['compare', 'RIA Ayam Penyet (a link to its DoorDash page) Biang! Biang! (a link to its DoorDash page) which one?', '', 2], ['compare', 'nandos or guzman tonight', '', 2],
  ['compare', 'Grilld, Gami or Zambrero for lunch? need protein', '', 3], ['compare', 'or would nandos be better', gami, 2], ['compare', 'cant decide between KFC and Maccas, 900 cals left', '', 2],
  ['options', 'What are my noodle options there?', biang], ['options', 'Gunna do sliced beef and what are my options for biangbiang', biang, 0, 1], ['options', 'If I did the sliced beef and some sort of noodle?', biang, 0, 1],
  ['options', 'what soups do they have', biang], ['options', 'which of the chicken ones is highest protein', gami], ['options', 'what burritos do they do at Guzman', ''], ['options', 'show me all the curries on there', ria],
  ['none', 'So what to get?', biang], ['none', 'any other options?', biang], ['none', 'what about the cumin beef roujiamo?', biang], ['none', 'the lamb one instead', biang], ['none', 'try Gami instead', biang],
  ['none', 'Biang! Biang! Swanston Street (a link to its DoorDash page)', ''], ['compare', "Sparrow's Philly Cheesesteaks (a link to its DoorDash page)", biang, 2], ['none', 'Check the biangbiang', ria],
  ['none', 'Thai or Indian tonight?', ''], ['none', 'Gami tonight?', ''], ['none', 'had nandos for lunch and a maccas sundae', ''], ['none', 'chicken or beef, which has more protein?', ''], ['none', 'should I get the burger or the tenders?', gami],
  ['none', 'good lunch spots in South Yarra?', ''], ['none', '2 eggs and toast', ''], ['none', 'what can I cook with noodles and beef', ''], ['none', 'Only had 1 egg', biang], ['none', 'how many calories in a big mac vs a whopper', ''],
  ['none', 'what should I have for dinner?', ''], ['none', 'which sides should I get?', gami], ['none', 'something spicier?', biang], ['none', 'Korean BBQ or hotpot, which is better for protein', ''], ['none', 'had the sliced beef and noodles from biang biang', biang]];
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' }), runs = Number(process.argv[2] || 3), f = path.join(__dirname, 'results/ledger.json');
  let wrong = 0, spent = 0; const got = cases.map(() => []), times = [], jobs = cases.flatMap((c, i) => Array.from({ length: runs }, () => i));
  for (let k = 0; k < jobs.length; k += 20) await Promise.all(jobs.slice(k, k + 20).map(async i => {
    const t0 = Date.now(), [kind, m, e, np, nw] = cases[i], r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 2000, messages: [{ role: 'user', content: ask(m, e) }], output_config: { effort: 'low', format: { type: 'json_schema', schema } } });
    times.push(Date.now() - t0); spent += (r.usage.input_tokens * 0.1 + r.usage.output_tokens * 0.5) / 1e6;
    const o = JSON.parse(r.content.filter(x => x.type === 'text').map(x => x.text).join('')), ok = o.kind === kind && (!np || o.places.length === np) && (!nw || o.with.length === nw) && (kind !== 'options' || o.dishes);
    if (!ok) wrong++; got[i].push((ok ? '' : 'XX:') + o.kind + (o.kind === 'compare' ? ' ' + o.places.join('/') : o.kind === 'options' ? ` ${o.dishes} +${o.with.join('/')}` : ''));
  }));
  cases.forEach((c, i) => console.log(c[0].padEnd(8) + '"' + c[1].slice(0, 60) + '"  ' + [...new Set(got[i])].join(' | ')));
  const l = JSON.parse(fs.readFileSync(f)); l.spent = +(l.spent + spent).toFixed(6); l.calls += jobs.length; fs.writeFileSync(f, JSON.stringify(l, null, 1));
  times.sort((x, y) => x - y); console.log(`${jobs.length - wrong}/${jobs.length} right, $${spent.toFixed(4)}, middle ${times[times.length >> 1]} ms, slowest ${times.at(-1)} ms`);
})().catch(e => { console.error('FAILED', e.status, e.message); process.exit(1); });
