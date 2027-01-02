// served-dishes.js into the app: Resources/served-dishes.json (how each dish comes, for the assistant when it's logging
// one) and recipes/served.json (the ones no table has yet: then run dish-calc.js and build-own-dishes.js).
//   node build-served-dishes.js     -> written, with each dish we'd already worked out another way set against it
const fs = require('fs'), path = require('path'), res = path.join(__dirname, '../../native/CheatDays/Resources');
const { K, D } = require('./served-dishes.js');
const load = f => { const x = JSON.parse(fs.readFileSync(path.join(res, f + '-foods.json'), 'utf8')); return Array.isArray(x) ? x : Object.values(x).find(Array.isArray); };
const T = { a: load('aus'), u: load('us'), t: load('tw'), j: load('jp'), i: load('ing') }, long = { a: 'au', u: 'us', t: 'tw', j: 'jp', i: 'ing' };
const same = s => s.trim().toLowerCase().replace(/\bdried\b/g, 'dry').replace(/\s+/g, ' ');
const F = {}, missing = [];
for (const [k, [t, name]] of Object.entries(K)) { F[k] = T[t].find(x => same(x.name) === same(name)); if (!F[k]) missing.push(`${k}: ${t} ${name}\n     near: ${T[t].filter(x => same(x.name).includes(same(name).split(/[, ]/)[0])).slice(0, 40).map(x => x.name).join(' ; ').slice(0, 900)}`); }
if (missing.length) { console.error('NOT IN THE TABLES:\n' + missing.join('\n')); process.exit(1); }
const ours = new Set(process.argv.includes('--fresh') ? [] : JSON.parse(fs.readFileSync(path.join(__dirname, 'built-dishes.json'), 'utf8')).filter(x => !x.served).map(x => same(x.name)));
const worked = JSON.parse(fs.readFileSync(path.join(__dirname, 'built-dishes.json'), 'utf8'));
// other names that are any plain food too: the assistant is told how the dish comes, but the tables don't match by them
const GENERAL = new Set(['beef noodle soup', 'pork dumplings', 'chicken rice', 'spicy noodles', 'rice porridge', 'pickled fish', 'dipping noodles', 'fried soba noodles', 'pork roll', 'beef bowl', 'fish curry', 'keema', 'rendang', 'korma', 'papaya salad', 'cold buckwheat noodles', 'dry chilli chicken', 'octopus balls', 'pork rib tea', 'sour soup dumplings', 'dosa with potato', 'chinese hamburger', 'indonesian salad', 'chicken soup', 'vietnamese roll']);
const out = [], recipes = [], seen = new Map(), apart = [];
const had = fs.existsSync(path.join(__dirname, 'recipes/served.json')) ? new Set(JSON.parse(fs.readFileSync(path.join(__dirname, 'recipes/served.json'), 'utf8')).map(x => same(x.dish))) : new Set();
for (const [cuisine, text] of Object.entries(D)) for (const line of text.trim().split('\n')) {
  const [dish, aka, parts, left] = line.split('|'), names = aka.split(';').map(s => s.trim()).filter(Boolean);
  let g = 0, kcal = 0, p = 0; const list = parts.split(',').map(s => { const [k, n] = s.trim().split(' '); if (!F[k] || !(+n > 0)) throw new Error(dish + ': ' + s); return [k, +n]; });
  for (const [k, n] of list) { g += n; kcal += F[k].kcal * n / 100; p += F[k].p * n / 100; }
  for (const n of [dish, ...names]) { const s = same(n); if (seen.has(s)) console.log(`   same name twice: ${n} (${seen.get(s)} and ${dish})`); seen.set(s, dish); }
  out.push({ n: dish, a: names, g: Math.round(g / 10) * 10, k: Math.round(kcal / 10) * 10, p: Math.round(p), parts: list.map(([k, n]) => `${K[k][2]} ${n} g`).join(', '), left: (left || '').trim() });
  const old = worked.find(x => same(x.name) === same(dish)), ownBefore = old && !had.has(same(dish));
  if (ownBefore) { const ok = old.kcal * old.serving_g / 100, op = old.p * old.serving_g / 100; apart.push([Math.abs(kcal / ok - 1), `${dish}: ${Math.round(kcal)} kcal ${Math.round(p)} g here, ${Math.round(ok)} kcal ${Math.round(op)} g from its recipe (${g} g, ${old.serving_g} g)`]); }
  else recipes.push({ dish, cuisine, aka: names.filter(n => !GENERAL.has(same(n))), serving_g: g, served: true, ingredients: list.map(([k, n]) => ({ food: K[k][1], g: n, table: long[K[k][0]] })), notes: 'as served: tools/food-data/served-dishes.js' });
}
fs.writeFileSync(path.join(res, 'served-dishes.json'), JSON.stringify(out));
fs.writeFileSync(path.join(__dirname, 'recipes/served.json'), JSON.stringify(recipes, null, 1));
apart.sort((a, b) => b[0] - a[0]);
console.log(`${out.length} dishes, ${recipes.length} new to the tables. Against the ${apart.length} we'd worked out from recipes: middle one ${Math.round(apart[apart.length >> 1][0] * 100)}% apart`);
console.log(apart.filter(x => x[0] > 0.2).map(x => `  ${Math.round(x[0] * 100)}%  ${x[1]}`).join('\n'));
if (process.argv.includes('--all')) console.log(out.map(x => `${x.n}: ${x.g} g, ${x.k} kcal, ${x.p} g`).join('\n'));
