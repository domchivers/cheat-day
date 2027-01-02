// The eating-out guides the assistant is handed for a cuisine (2 Jan): what to order at each kind of place, a usual serve
// of each dish, and its numbers worked out from the app's own tables (never typed in by hand, never the model's memory).
//   node build-cuisine-guide.js   -> native/CheatDays/Resources/cuisine-guide.json, and the guides printed
// A dish is [what it is, its usual serve, [[table, the table's exact name, grams as eaten], ...]].
const fs = require('fs'), path = require('path'), res = path.join(__dirname, '../../native/CheatDays/Resources');
const T = {}; for (const [k, f] of Object.entries({ b: 'built', t: 'tw', j: 'jp', d: 'dishes', a: 'aus', u: 'us', i: 'ing' })) {
  const x = JSON.parse(fs.readFileSync(path.join(res, f + '-foods.json'), 'utf8')); T[k] = Array.isArray(x) ? x : Object.values(x).find(Array.isArray);
}
const same = s => s.trim().toLowerCase().replace(/\s+/g, ' ');
const missing = [];
// ['s', a dish in served-dishes.js]: its own serve and numbers (run build-served-dishes.js first)
const served = JSON.parse(fs.readFileSync(path.join(res, 'served-dishes.json'), 'utf8'));
const s = (what, dish) => { const d = served.find(x => x.n === dish); if (!d) { missing.push('served: ' + dish); return [what, '', { kcal: 0, p: 0 }]; } return [what, 'about ' + d.g + ' g', { kcal: d.k, p: d.p }]; };
const sum = (parts) => !Array.isArray(parts) ? parts : parts.reduce((t, [k, name, g]) => {
  const e = T[k].find(x => same(x.name) === same(name)); if (!e) { missing.push(k + ': ' + name); return t; }
  return { kcal: t.kcal + e.kcal * g / 100, p: t.p + e.p * g / 100 };
}, { kcal: 0, p: 0 });
const oil = g => ['a', 'Oil, canola', g], rice = g => ['a', 'Rice, white, boiled or rice cooker, no added salt', g], thigh = g => ['a', 'Chicken, thigh, lean flesh, baked, no added fat', g];
const skinChicken = g => ['a', "Chicken, whole, lean, skin & fat, baked, roasted, fried, grilled or BBQ'd, added fat", g], gochujang = g => ['i', 'Gochujang', g];
const shoulder = g => ['u', 'Pork, fresh, shoulder, whole, separable lean and fat, cooked, roasted', g], egg = g => ['a', 'Egg, chicken, whole, hard-boiled', g];
const salmon = g => ['a', 'Salmon, Atlantic, fillet, raw', g], tuna = g => ['a', 'Tuna, yellowfin, fillet, raw', g], prawn = g => ['a', 'Prawn, banana, aquacultured, purchased cooked', g];

const guides = {
  chinese: { how: 'Dishes go in the middle with a bowl of rice each: about one dish a person, plus one of greens. Hotpot is ordered by the plate, and noodle shops are a bowl each.', places: {
    'Sichuan and Hunan': [
      ['shui zhu yu or shui zhu niu rou, fish or beef poached in chilli and Sichuan pepper broth', 'a share, 300 g', [['b', 'Boiled fish in chilli oil', 300]]],
      ['kou shui ji, cold poached chicken in chilli oil and sesame', 'a plate, 150 g chicken', [thigh(150), ['b', 'Hotpot dipping sauce, sesame', 25], oil(8)]],
      ['mapo doufu, soft tofu and mince in chilli bean sauce', 'a share, 250 g', [['j', 'Mapo tofu', 250]]],
      ['yu xiang rou si, fish-fragrant shredded pork', 'a share, 200 g', [['b', 'Fish-fragrant shredded pork', 200]]],
      ['hui guo rou, twice-cooked pork belly with leeks', 'a share, 150 g', [['b', 'Twice-cooked pork', 150]]],
      ['duo jiao yu tou, Hunan fish head under chopped salted chillies', 'a share, 250 g', [['b', 'Chilli fish head, Hunan', 250]]],
      ['dan dan mian, noodles with chilli, sesame and crisp pork', 'a bowl, 300 g', [['b', 'Dan dan noodles', 300]]]],
    "Lanzhou, Xi'an and northern": [
      ['niu rou lamian, hand-pulled noodles in clear beef broth with chilli oil', 'a bowl, 700 g', [['b', 'Lanzhou beef noodle soup', 700]]],
      ['a side plate of sliced beef (jia rou, extra beef)', '80 g', [['u', 'Beef, flank, steak, separable lean only, trimmed to 0" fat, choice, cooked, braised', 80]]],
      ['zi ran yang rou, stir-fried cumin lamb', 'a share, 200 g', [['b', 'Cumin lamb', 200]]],
      ['yang rou chuan, charcoal lamb skewers with cumin', '5 skewers, 125 g', [['b', 'Lamb skewers, cumin', 125]]],
      ['roujiamo, chopped braised pork in flatbread', 'one, 180 g', [['b', 'Roujiamo', 180]]],
      ['biang biang mian, wide belt noodles with chilli and garlic', 'a bowl, 450 g', [['b', 'Biangbiang noodles', 450]]],
      s('biang biang mian with spicy braised beef', 'Biang biang noodles, spicy beef'),
      s('liang ban niu rou, cold sliced beef shin in chilli oil', 'Sliced beef in chilli oil'),
      s('da pan ji, big plate chicken with potato and wide noodles', 'Big plate chicken'),
      s('suan tang shui jiao, lamb dumplings in sour chilli soup', 'Dumplings in chilli oil and vinegar'),
      ['pai huang gua, smashed garlic cucumber', 'a plate, 150 g', [['b', 'Smashed cucumber salad', 150]]]],
    'Cantonese roast meats and noodles': [
      ['see yau gai, soy sauce chicken, skin on', '150 g', [skinChicken(150)]],
      ['char siu, honey-glazed roast pork', '120 g', [['t', 'Char siu', 120]]],
      ['siu aap, roast duck', '120 g off the bone', [['a', 'Duck, marinated, cooked', 60], ['u', 'Duck, young duckling, domesticated, White Pekin, leg, meat and skin, bone in, cooked, roasted', 60]]],
      ['siu yuk, crispy pork belly', '100 g', [['u', 'Pork, fresh, spareribs, separable lean and fat, cooked, roasted', 100]]],
      ['ching jing yu, whole steamed fish with ginger, spring onion and hot oil', 'a share, 180 g', [['a', 'Bream, fillet, steamed, no added fat', 180], oil(8)]],
      ['wonton min, prawn wonton noodle soup', 'a bowl, 600 g', [['b', 'Wonton noodle soup', 600]]],
      ['ngau nam min, braised beef brisket noodle soup', 'a bowl, 650 g', [['b', 'Beef brisket noodle soup', 650]]]],
    'Dim sum (yum cha)': [
      ['siu mai, pork and prawn', '4 pieces', [['t', 'Siu mai', 100]]],
      ['har gow, prawn dumplings', '4 pieces', [['d', 'Wonton, dumpling or pot sticker, steamed', 100]]],
      ['pai gwut, steamed spare ribs in black bean', 'a basket, 70 g of meat', [['u', 'Pork, fresh, spareribs, separable lean and fat, cooked, braised', 70]]],
      ['ha cheung, silky rice noodle roll with prawn', 'a plate of 3', [['a', 'Noodle, rice stick, boiled, drained', 130], prawn(50), oil(5)]],
      ['xiao long bao, soup dumplings', '6 pieces', [['t', 'Xiaolongbao', 150]]],
      ['char siu bao', 'one', [['t', 'Char siu bao', 60]]],
      ['lo bak go, pan-fried turnip cake', '2 slices', [['t', 'Turnip cake, Cantonese style', 140], oil(5)]],
      ['daan taat, egg tart', 'one', [['t', 'Egg tart', 55]]]],
    'Hotpot, what goes in the pot for one': [
      ['sliced beef', 'a plate, 150 g raw', [['t', 'Beef chuck tender slices, hot pot', 150]]],
      ['fatty beef belly slices', 'half a plate, 75 g raw', [['t', 'Beef belly slices, hot pot', 75]]],
      ['prawns', '100 g', [prawn(100)]],
      ['tofu', '120 g', [['t', 'Tofu, firm', 120]]],
      ['fish balls', '5, about 80 g', [['t', 'Fish ball, cod', 80]]],
      ['sesame dip with garlic and coriander', '2 tbsp, 40 g', [['b', 'Hotpot dipping sauce, sesame', 40]]]] } },
  korean: { how: 'Barbecue is ordered by the plate of meat to share, about 200 g raw each, and comes with free banchan (kimchi, beansprouts, pickles), lettuce and ssamjang; a stew or cold noodles finish it. Fried chicken is a half or whole bird to share.', places: {
    'Barbecue': [
      ['galbi, soy-marinated short rib', '150 g cooked', [['d', 'Beef, shortribs', 150]]],
      ['bulgogi, thin sweet soy beef', '150 g cooked', [['b', 'Bulgogi, beef', 150]]],
      ['samgyeopsal, thick-cut pork belly in a lettuce wrap', '150 g cooked', [['b', 'Samgyeopsal', 150]]],
      ['dwaeji bulgogi (jeyuk), pork shoulder in gochujang', '150 g cooked', [shoulder(150), gochujang(20)]],
      ['dak galbi, chicken thigh in gochujang with cabbage', '180 g chicken', [thigh(180), gochujang(25), oil(5)]],
      ['bossam, sliced boiled pork with oyster kimchi and wraps', '150 g pork', [shoulder(150), ['a', 'Kim chi (kimchi)', 80]]]],
    'Stews, rice and noodles': [
      ['sundubu jjigae, soft tofu and seafood stew with an egg', 'a pot, 450 g', [['b', 'Sundubu jjigae', 450]]],
      ['kimchi jjigae with pork', 'a pot, 450 g', [['b', 'Kimchi jjigae', 450]]],
      ['doenjang jjigae, soybean paste stew', 'a small pot, 300 g', [['b', 'Doenjang jjigae', 300]]],
      ['samgyetang, a whole young chicken stuffed with rice in ginseng broth', 'a bowl, 250 g chicken', [skinChicken(250), rice(100)]],
      ['dolsot bibimbap', 'a bowl, 450 g', [['b', 'Bibimbap', 450]]],
      ['mul naengmyeon, icy buckwheat noodles in beef broth', 'a bowl, 600 g', [['b', 'Naengmyeon, mul', 600]]],
      ['haemul pajeon, seafood and spring onion pancake', 'a third, 120 g', [['b', 'Haemul pajeon', 120]]],
      ['japchae, glass noodles with beef', 'a share, 150 g', [['b', 'Japchae', 150]]]],
    'Fried chicken': [
      ['yangnyeom chicken, double-fried in sweet chilli glaze', 'half a bird, 250 g off the bone', [['b', 'Korean fried chicken, yangnyeom', 250]]],
      ['huraideu chicken, plain double-fried, crackling skin', 'half a bird, 250 g off the bone', [['u', 'Fast Foods, Fried Chicken, Thigh, meat and skin and breading', 125], ['u', 'Fast Foods, Fried Chicken, Breast, meat and skin and breading', 125]]],
      ['boneless fried thigh (sunsal), sauce to dip', '200 g', [['j', 'Karaage, fried chicken', 200]]],
      ['ganjang chicken wings, soy garlic glaze', '6 wings, 180 g off the bone', [['d', 'Chicken wing, grilled without sauce', 150], oil(8), ['d', 'Teriyaki sauce', 30]]],
      ['tteokbokki, chewy rice cakes in chilli sauce', 'a share, 150 g', [['d', 'Dukboki or Tteokbokki, Korean', 150]]]] } },
  japanese: { how: 'An izakaya is small plates a few at a time to share, about three each, with rice or noodles last. Ramen, donburi and set meals are one each.', places: {
    'Izakaya': [
      ['yakitori momo, charcoal chicken thigh, salt or tare', '3 skewers, 100 g', [['a', 'Chicken, thigh, lean flesh, skin & fat, baked, no added fat', 100]]],
      ['sashimi moriawase, salmon and tuna', '120 g', [salmon(60), tuna(60)]],
      ['saba shioyaki, salt-grilled mackerel', 'a fillet, 120 g', [['u', 'Fish, mackerel, Pacific and jack, mixed species, cooked, dry heat', 120]]],
      ['gyu tataki, seared beef with ponzu', '120 g', [['u', 'Beef, top sirloin, steak, separable lean only, trimmed to 0" fat, all grades, cooked, broiled', 120]]],
      ['karaage, fried marinated chicken', '5 pieces, 130 g', [['j', 'Karaage, fried chicken', 130]]],
      ['agedashi dofu, fried tofu in dashi', '150 g', [['j', 'Atsuage, thick deep-fried tofu', 150]]],
      ['edamame', 'a bowl, 80 g shelled', [['d', 'Edamame, cooked', 80]]],
      ['gyoza, pan-fried', '5 pieces, 100 g', [['d', 'Wonton, dumpling or pot sticker, fried', 100]]]],
    'Ramen, udon and soba': [
      ['shoyu ramen', 'a bowl, 600 g', [['b', 'Ramen, shoyu', 600]]],
      ['tonkotsu ramen', 'a bowl, 650 g', [['b', 'Ramen, tonkotsu', 650]]],
      ['extra chashu, braised pork', '2 slices, 50 g', [shoulder(50)]],
      ['ajitama, soy-marinated soft egg', 'one', [egg(55)]],
      ['kitsune udon, with sweet fried tofu', 'a bowl, 600 g', [['b', 'Udon, kitsune', 600]]]],
    'Rice bowls and sets': [
      ['oyakodon, chicken and soft egg on rice', 'a bowl, 450 g', [['b', 'Oyakodon', 450]]],
      ['gyudon, simmered beef on rice', 'a bowl, 400 g', [['b', 'Gyudon', 400]]],
      ['katsudon, pork cutlet and egg on rice', 'a bowl, 500 g', [['b', 'Katsudon', 500]]],
      ['chirashi, sashimi over sushi rice', 'a bowl, 130 g fish', [salmon(50), tuna(50), prawn(30), rice(220)]],
      ['unadon, grilled eel on rice', '120 g eel', [['d', 'Fish, eel', 120], rice(220)]]] } },
  indian: { how: 'Curries go in the middle with bread and rice to share: about one dish a person, one of them a dal, plus something from the tandoor to start. Thalis and dosas are one each.', places: {
    'From the tandoor': [
      ['tandoori murgh, chicken on the bone', 'half a bird, 200 g off the bone', [['d', 'Chicken, NS as to part, rotisserie, NS as to skin eaten', 200]]],
      ['seekh kebab, spiced lamb mince off the skewer', '2, 120 g', [['b', 'Kofta, lamb', 120]]],
      ['tandoori jhinga, charred king prawns', '150 g', [['d', 'Shrimp, grilled', 150]]],
      ['machli tikka, fish marinated in yoghurt and mustard', '150 g', [['a', 'Barramundi, aquacultured, fillet, steamed with no added fat', 150], ['a', 'Yoghurt, natural, regular fat (~3%)', 30]]]],
    'Curries and rice': [
      ['lamb rogan josh, Kashmiri chilli and yoghurt', '300 g', [['b', 'Lamb rogan josh', 300]]],
      ['keema matar, dry-spiced lamb mince with peas', '220 g', [['a', 'Lamb, mince, stir-fried, no added fat', 150], oil(12), ['a', 'Pea, green, fresh, boiled, drained', 50]]],
      ['goat curry on the bone', '180 g goat in gravy', [['d', 'Goat', 180], oil(18)]],
      ['butter chicken (murgh makhani)', '300 g', [['b', 'Butter chicken', 300]]],
      ['palak paneer', '250 g', [['b', 'Palak paneer', 250]]],
      ['dal tadka, yellow lentils with fried garlic and cumin', '200 g', [['b', 'Dal tadka', 200]]],
      ['chana masala', '200 g', [['b', 'Chana masala', 200]]],
      ['hyderabadi chicken biryani', 'a plate, 450 g', [['b', 'Chicken biryani', 450]]],
      ['plain naan', 'one, 90 g', [['b', 'Naan, plain', 90]]],
      ['roti', 'one, 45 g', [['b', 'Chapati', 45]]],
      ['raita', '100 g', [['b', 'Raita', 100]]]],
    'South Indian': [
      ['masala dosa with sambar and coconut chutney', 'one, 250 g, with 150 g sambar', [['b', 'Dosa, masala', 250], ['b', 'Sambar', 150]]],
      ['idli with sambar', '3, with 200 g sambar', [['b', 'Idli', 150], ['b', 'Sambar', 200]]],
      ['chicken chettinad, black pepper and roasted coconut', '180 g chicken in gravy', [thigh(180), oil(15)]]] } },
  thai: { how: 'Dishes go in the middle with jasmine rice: about one a person, with one salad and one curry or soup among them. Noodles and fried rice are a plate each.', places: {
    'From the grill and salads': [s('gai yang, charcoal chicken with jaew', 'Thai grilled chicken'), s('suea rong hai (crying tiger), grilled beef with jaew', 'Crying tiger'), s('larb moo, warm pork mince salad with lime and toasted rice', 'Larb'), s('yum nua, grilled beef salad', 'Thai beef salad'), s('som tam, pounded green papaya salad', 'Som tam')],
    'Curries and soups': [s('gaeng keow wan gai, green curry with chicken', 'Green curry, chicken'), s('panang neua, thick beef curry with lime leaf', 'Panang curry'), s('massaman neua, slow-cooked beef with potato and peanut', 'Massaman curry, beef'), s('tom yum goong, hot and sour prawn soup', 'Tom yum goong'), s('tom kha gai, chicken in coconut and galangal', 'Tom kha gai')],
    'Noodles and rice, one each': [s('pad kra pao gai kai dao, holy basil chicken on rice with a fried egg', 'Pad kra pao, chicken, with rice'), s('khao soi gai, Chiang Mai curry noodles', 'Khao soi'), s('pad see ew gai', 'Pad see ew, chicken'), s('pad thai', 'Pad thai, chicken'), s('kuay teow reua, boat noodles, a small bowl or two', 'Thai boat noodles'), ['jasmine rice', 'a bowl, 180 g', [rice(180)]]] } },
  vietnamese: { how: 'A bowl or a plate each at most places; at a bigger table, a few plates in the middle with rice, herbs and nuoc cham.', places: {
    'Soups': [s('pho bo tai, rare beef pho', 'Pho, beef'), s('pho ga, chicken pho', 'Pho, chicken'), s('bun bo Hue, spicy lemongrass beef and pork noodle soup', 'Bun bo Hue'), s('bo kho, lemongrass beef stew', 'Beef stew, Vietnamese')],
    'Grilled, with noodles or rice': [s('bun thit nuong, chargrilled pork on cold vermicelli', 'Vermicelli with grilled pork'), s('bun cha, Hanoi pork patties and belly with dipping broth', 'Bun cha'), s('com tam suon, broken rice with a grilled pork chop and egg', 'Com tam, grilled pork chop')],
    'To share': [s('bo luc lac, shaking beef', 'Shaking beef'), s('banh xeo, crisp turmeric crepe with pork and prawn', 'Banh xeo'), s('muc rang muoi, salt and pepper squid', 'Salt and pepper squid')],
    'Rolls': [s('banh mi thit, pork roll', 'Banh mi, pork')] } },
  malaysian: { how: 'Mostly a plate or bowl each. Penyet and bakar plates come with tofu, tempeh and sambal, with rice ordered on top; satay and roti are for the table.', places: {
    'Indonesian': [s('ayam penyet, smashed fried chicken with sambal, rice not counted', 'Ayam penyet'), s('ayam bakar, grilled chicken in sweet soy, rice not counted', 'Ayam bakar'), s('bebek penyet, crisp fried duck, rice not counted', 'Bebek penyet'), s('iga bakar, grilled beef ribs, rice not counted', 'Iga bakar'), s('nasi padang with beef rendang', 'Nasi padang with rendang'), s('sate ayam with peanut sauce', 'Satay, chicken, with peanut sauce'), s('soto betawi, Jakarta beef and coconut soup', 'Soto betawi'), s('bakso, meatball noodle soup', 'Bakso'), s('gado-gado', 'Gado-gado'), ['steamed rice', 'a bowl, 180 g', [rice(180)]]],
    'Malaysian and Singaporean': [s('nasi lemak ayam', 'Nasi lemak'), s('Hainanese chicken rice', 'Hainanese chicken rice'), s('curry laksa', 'Laksa, curry'), s('char kway teow', 'Char kway teow'), s('bak kut teh, pork rib and garlic broth', 'Bak kut teh'), s('roti canai with dal', 'Roti canai')] } },
};
const out = {};
for (const [k, g] of Object.entries(guides)) {
  out[k] = g.how + '\n' + Object.entries(g.places).map(([place, dishes]) => place + ': ' + dishes.map(([what, serve, parts]) => {
    const n = sum(parts); return `${what} (${serve}): ${Math.round(n.kcal / 10) * 10} kcal, ${Math.round(n.p)} g protein`;
  }).join('; ') + '.').join('\n');
}
if (missing.length) { console.error('NOT IN THE TABLES:\n' + missing.join('\n')); process.exit(1); }
fs.writeFileSync(path.join(res, 'cuisine-guide.json'), JSON.stringify(out, null, 1));
console.log(Object.entries(out).map(([k, t]) => `## ${k} (${t.length} characters)\n${t}`).join('\n\n'));
