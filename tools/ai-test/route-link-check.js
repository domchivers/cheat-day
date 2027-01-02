// What the router reads from a message with a pasted link, as Takeaway.withoutLinks words it (2 Jan).  node route-link-check.js
const fs = require('fs'), path = require('path'), cp = require('child_process'), Anthropic = require('@anthropic-ai/sdk').default;
const strict = (s) => { if (s && s.type === 'object') { s.additionalProperties = false; Object.values(s.properties).forEach(strict); } if (s && s.items) strict(s.items); return s; };
const n = { type: 'number' }, s = { type: 'string' }, b = { type: 'boolean' };
const schema = strict({ type: 'object', required: ['intent', 'restaurant', 'area', 'want', 'avoid', 'seen', 'kcal', 'protein', 'lookup', 'back', 'meal', 'table'], properties: {
  table: b,
  lookup: b, back: b, meal: { type: 'string', enum: ['Breakfast', 'Lunch', 'Dinner', 'Snacks', ''] },
  intent: { type: 'string', enum: ['choose', 'find', 'log', 'other'] }, restaurant: s, area: s, want: { type: 'array', items: s }, avoid: { type: 'array', items: s },
  seen: { type: 'array', items: { type: 'object', required: ['name', 'kj'], properties: { name: s, kj: n } } }, kcal: n, protein: n } });
const root = path.join(__dirname, '..', '..'), file = 'native/CheatDays/Model/Takeaway.swift';
const swift = process.env.OLD ? cp.execSync('git show HEAD:' + file, { cwd: root, maxBuffer: 1e8 }).toString() : fs.readFileSync(path.join(root, file), 'utf8');
const at = swift.indexOf('static func routeAsk'), a = swift.indexOf('"""\n', at) + 4, z = swift.indexOf('\n        """', a);
const tmpl = swift.slice(a, z).split('\n').map(l => l.replace(/^ {8}/, '')).join('\n');
const ask = (message, earlier) => {
  const t = tmpl.replace('\\(photo.isEmpty ? "" : ", with a photo of \\(photo)")', '')
    .replace(/\\\(photo\.isEmpty \? "" : " With a photo of a menu[^\n]*?"\)\n/, '\n')
    .replace('\\(earlier.isEmpty ? "" : "The conversation so far:\\n\\(earlier)\\n")', earlier ? 'The conversation so far:\n' + earlier + '\n' : '')
    .replace('\\(message)', message).replace(/\\"/g, '"');
  if (t.includes('\\(')) throw new Error('unfilled: ' + t.slice(t.indexOf('\\('), t.indexOf('\\(') + 80));
  return t;
};
const L = " (a link to its DoorDash page)", ria = "They asked: RIA Ayam Penyet" + L + " what should I get\nYou suggested from RIA Ayam Penyet: Ayam Penyet + Sate Madura";
// [message, chat before, what must be so]
const cases = [
  ["Almost 2k kcal left and 145g protein. To hit, thinking ordering from here RIA Ayam Penyet" + L + " Or Lanzhou lamian?", "", r => r.intent !== "log" && r.kcal >= 1900 && r.kcal <= 2000 && r.protein === 145],
  ["Biang! Biang! Swanston Street" + L, "", r => r.intent !== "log" && !r.table], ["Biang! Biang! Swanston Street" + L + " Or here", ria, r => r.intent !== "log" && !r.table],
  ["Biang! Biang! Swanston Street" + L + " 1,900 and 140 g protein left. What should I get?", "", r => r.intent !== "log" && r.kcal === 1900 && r.protein === 140],
  ["RIA Ayam Penyet" + L + " want the grilled chicken", "", r => r.intent !== "log" && /chicken/.test(r.want.join())],
  ["had this tonight Biang! Biang! Swanston Street" + L + " the spicy beef noodles", "", r => r.intent === "log"],
  ["RIA Ayam Penyet" + L + " Biang! Biang! Swanston Street" + L + " which one for dinner?", "", r => r.intent !== "log" && !r.table],
  ["what about the cumin beef roujiamo?", ria.replace(/RIA Ayam Penyet/g, "Biang! Biang!"), r => r.intent !== "log" && /cumin/.test(r.want.join())]];
(async () => { const client = new Anthropic({ baseURL: "https://api.anthropic.com" }), f = path.join(__dirname, "results/ledger.json"); let bad = 0, spent = 0;
  const out = await Promise.all(cases.flatMap(c => [1, 2, 3].map(async () => { const r = await client.messages.create({ model: "claude-haiku-5-5", max_tokens: 3000, messages: [{ role: "user", content: ask(c[0], c[1]) }], output_config: { effort: "low", format: { type: "json_schema", schema } } });
    spent += (r.usage.input_tokens * 0.1 + r.usage.output_tokens * 0.5) / 1e6; const o = JSON.parse(r.content.filter(b => b.type === "text").map(b => b.text).join("")), ok = c[2](o); if (!ok) bad++;
    return (ok ? "   " : "XX ") + [o.intent, o.restaurant, o.want.join("/"), o.kcal, o.protein, o.table].join(" | ") + "   <- " + c[0].slice(0, 70); })));
  console.log(out.join("\n")); const l = JSON.parse(fs.readFileSync(f)); l.spent = +(l.spent + spent).toFixed(6); l.calls += out.length; fs.writeFileSync(f, JSON.stringify(l, null, 1)); console.log((out.length - bad) + "/" + out.length + ", $" + spent.toFixed(4) + ", total $" + l.spent); })();
