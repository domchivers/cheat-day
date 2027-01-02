// How dishes come when you order them (2 Jan): one usual restaurant or takeaway serve of each, part by part, in the grams
// that reach the table (cooked). The weights are our own typical serves, not anyone's published ones; the numbers are
// worked out from the food tables by build-served-dishes.js, never typed in.
// K: a part's short name -> [table, the table's exact name, what the assistant is told it is]
// D: dish | other names | part grams, part grams... | what is usually left behind (optional)
const K = {
  // noodles, rice, breads
  wide: ['i', 'Hand-pulled noodles, boiled', 'wide hand-pulled noodles, boiled'], pulled: ['i', 'Hand-pulled noodles, boiled', 'hand-pulled noodles, boiled'],
  egg_noodle: ['a', 'Noodle, wheat with egg, plain, boiled, no added fat', 'egg noodles, boiled'], ramen: ['j', 'Ramen noodles, boiled', 'ramen noodles, boiled'],
  udon: ['j', 'Udon, boiled', 'udon, boiled'], soba: ['a', 'Noodle, soba, boiled, drained', 'soba, boiled'], rn: ['a', 'Noodle, rice stick, boiled, drained', 'rice noodles, boiled'],
  glass: ['u', 'Noodles, chinese, cellophane or long rice (mung beans), dehydrated', 'glass noodles (dry weight)'],
  rice: ['a', 'Rice, white, boiled or rice cooker, no added salt', 'white rice, cooked'], tteok: ['i', 'Tteok, rice cake', 'chewy rice cakes'], lontong: ['i', 'Lontong', 'pressed rice cake'],
  naan: ['a', 'Bread, Naan, commercial', 'flatbread'], wrapper: ['i', 'Hand-pulled noodles, boiled', 'dumpling wrappers, boiled'], flour: ['a', 'Flour, wheat, white, plain', 'flour in the batter or coating (dry weight)'],
  // meat and fish, cooked
  shin: ['a', 'Beef, casserole meat, boneless or bone-in, shin, lean, casseroled, no added fat', 'braised beef shin'], brisket: ['u', 'Beef, brisket, whole, separable lean only, trimmed to 0" fat, all grades, cooked, braised', 'braised beef brisket'],
  beef: ['a', 'Beef, strips, untrimmed, casseroled, no added fat', 'sliced beef, cooked'], steak: ['a', 'Beef, steak, no fat removed, boiled, casseroled, microwaved, poached, steamed or stewed, no added fat', 'beef steak, cooked'],
  rib: ['u', 'Beef, chuck, short ribs, boneless, separable lean and fat, trimmed to 0" fat, choice, cooked, braised', 'beef short rib meat, off the bone'], bmince: ['a', 'Beef, mince, regular fat, stir-fried, no added fat', 'beef mince, cooked'],
  lamb: ['a', 'Lamb, diced, untrimmed, casseroled, no added fat', 'lamb, cooked'], lmince: ['a', 'Lamb, mince, stir-fried, no added fat', 'lamb mince, cooked'],
  pork: ['a', 'Pork, forequarter shoulder roast, untrimmed, BBQ\'d, no added fat', 'pork shoulder, cooked'], belly: ['a', 'Pork, belly, rind removed, baked, no added fat', 'pork belly, cooked'],
  pmince: ['a', 'Pork, mince, as purchased, fried, no added fat', 'pork mince, cooked'], loin: ['a', 'Pork, medallion or loin steak, lean, fried, no added fat', 'pork loin, cooked'],
  chicken: ['a', 'Chicken, thigh, lean flesh, casseroled, no added fat', 'chicken thigh, cooked'], skin_chicken: ['a', 'Chicken, thigh, lean flesh, skin & fat, baked, no added fat', 'chicken with skin, off the bone'],
  breast: ['a', 'Chicken, breast, lean flesh, casseroled, no added fat', 'chicken breast, cooked'], duck: ['u', 'Duck, young duckling, domesticated, White Pekin, leg, meat and skin, bone in, cooked, roasted', 'duck with skin, off the bone'],
  prawn: ['a', 'Prawn, black tiger, aquacultured, purchased cooked', 'prawns, cooked'], squid: ['a', 'Squid or calamari, fried, no added fat', 'squid, cooked'], white_fish: ['a', 'Bream, fillet, steamed, no added fat', 'white fish, cooked'],
  eel: ['u', 'Fish, eel, mixed species, cooked, dry heat', 'grilled eel'], salmon: ['a', 'Salmon, Atlantic, fillet, raw', 'raw salmon'],
  mussel: ['u', 'Mollusks, mussel, blue, cooked, moist heat', 'mussels, cooked'], fishcake: ['i', 'Eomuk, Korean fish cake', 'fish cake'], spam: ['u', 'Luncheon meat, pork with ham, minced, canned, includes SPAM (Hormel)', 'luncheon meat'],
  meatball: ['u', 'Meatballs, frozen, Italian style', 'meatballs'], egg: ['a', 'Egg, chicken, whole, hard-boiled', 'egg'], fegg: ['a', 'Egg, chicken, whole, fried, no fat added', 'fried egg'],
  // soy, pulses, dairy, nuts
  tofu: ['t', 'Tofu, firm', 'tofu'], ftofu: ['j', 'Atsuage, thick deep-fried tofu', 'fried tofu'], tempeh: ['j', 'Tempeh', 'tempeh'], chick: ['a', 'Chickpea, dried, boiled, drained', 'chickpeas, cooked'], lentil: ['a', 'Lentil, dried, boiled, drained', 'lentils, cooked'],
  paneer: ['u', 'Cheese, white, queso blanco', 'paneer'], yog: ['a', 'Yoghurt, natural, regular fat (~3%)', 'yoghurt'], cream: ['a', 'Cream, thickened, regular fat (~35%)', 'cream'], butter: ['a', 'Butter, plain, salted', 'butter'],
  coco: ['a', 'Coconut, milk, canned, regular fat', 'coconut milk'], peanut: ['u', 'Peanuts, all types, dry-roasted, without salt', 'peanuts'], sesame: ['a', 'Seed, sesame, unsalted', 'sesame seeds'], tahini: ['u', 'Seeds, sesame butter, tahini, from roasted and toasted kernels (most common type)', 'sesame paste'],
  cashew: ['u', 'Nuts, cashew nuts, raw', 'cashews'],
  // vegetables
  veg: ['a', 'Cabbage, Chinese, boiled, drained', 'greens and herbs'], sprouts: ['u', 'Mung beans, mature seeds, sprouted, cooked, boiled, drained, without salt', 'beansprouts'], onion: ['a', 'Onion, mature, brown skinned, peeled, fresh, fried, no added fat', 'onion'],
  pepper: ['a', 'Capsicum, red, fresh, raw', 'peppers'], potato: ['a', 'Potato, pale skin, peeled, boiled, drained', 'potato, cooked'], tomato: ['a', 'Tomato, common, raw', 'tomato'], carrot: ['a', 'Carrot, mature, peeled, fresh, boiled, drained', 'carrot'],
  kimchi: ['a', 'Kim chi (kimchi)', 'kimchi'], cucumber: ['u', 'Cucumber, peeled, raw', 'cucumber'], papaya: ['u', 'Papayas, raw', 'green papaya'], spinach: ['u', 'Spinach, cooked, boiled, drained, without salt', 'spinach, cooked'], eggplant: ['u', 'Eggplant, cooked, boiled, drained, without salt', 'eggplant'],
  // what it's cooked and dressed in
  oil: ['a', 'Oil, canola', 'oil, including chilli oil'], soy: ['a', 'Sauce, soy, commercial', 'soy and vinegar'], fishs: ['a', 'Sauce, fish, commercial', 'fish sauce'], sugar: ['a', 'Sugar, white, granulated or lump', 'sugar in the sauce'],
  goch: ['i', 'Gochujang', 'gochujang'], kecap: ['i', 'Jaggery', 'sugar in the sweet soy glaze'], sambal: ['i', 'Sambal belacan', 'sambal'], nuoc: ['i', 'Nuoc cham', 'nuoc cham dipping sauce'], miso: ['u', 'Miso', 'miso'],
  broth: ['u', 'Soup, beef broth or bouillon canned, ready-to-serve', 'broth'], starch: ['u', 'Cornstarch', 'starch thickening or coating'], cocochut: ['i', 'Coconut chutney', 'coconut chutney'], dosab: ['i', 'Dosa batter', 'dosa batter'],
  curry: ['j', 'Curry roux', 'curry roux'], mayo: ['u', 'Salad dressing, mayonnaise, regular', 'mayonnaise'],
};
const D = {
  Chinese: `
Biang biang noodles, spicy beef|biang biang noodle with spicy beef;biangbiang beef noodles;youpo noodles with beef|wide 380, shin 110, oil 25, veg 30, soy 15, sesame 3|about half the chilli oil and the dark sauce under it
Biang biang noodles, tomato and egg|biangbiang noodle with tomato and egg;tomato egg biang biang|wide 380, egg 70, tomato 120, oil 22, soy 10, sugar 4|the sauce at the bottom
Biang biang noodles, five in one|five in one biang biang;five in one biangbiang noodle|wide 380, pmince 50, pork 50, egg 40, tomato 40, potato 30, carrot 20, oil 25, soy 15|about half the chilli oil
Biang biang noodles, big plate chicken|biangbiang noodle with big plate chicken|wide 380, chicken 110, potato 60, pepper 40, oil 22, soy 15|the sauce at the bottom
Biang biang noodles, stewed pork|biangbiang noodle with stewed pork;saozi biang biang|wide 380, pork 80, carrot 30, potato 30, oil 25, soy 15|about half the chilli oil
Biangbiang noodles|biang biang noodles;biangbiang noodle;wide hand pulled noodles;hand pulled wide noodles;hand pulled noodles;wide belt noodles;biang biang mian;youpo che mian;oil splashed noodles|wide 380, veg 40, oil 25, soy 15|about half the chilli oil
Lanzhou beef noodle soup|lanzhou lamian;niu rou lamian;beef lamian|pulled 300, shin 45, broth 400, oil 10, veg 30|most of the broth, and the chilli oil floating on it
Liangpi|cold skin noodles;cold rice noodle;signature cold rice noodle|rn 300, tofu 30, sprouts 40, cucumber 40, oil 15, tahini 8, soy 20|some of the dressing
Sliced beef in chilli oil|signature sliced beef with chili oil;sliced beef in chili oil;sliced beef in chili sauce;sliced beef in chilli sauce;cold sliced beef;niu rou liang pian|shin 140, oil 30, soy 20, peanut 5, sesame 4|most of the chilli oil: about 15 g stays on the meat
Fuqi feipian|husband and wife beef;sliced beef and ox tongue in chilli oil|shin 100, steak 60, oil 30, soy 20, peanut 10|most of the chilli oil: about 15 g stays on the meat
Mouthwatering chicken|kou shui ji;saliva chicken;sichuan cold chicken|chicken 180, oil 30, tahini 8, soy 20, peanut 8|about half the chilli oil
Roujiamo|rou jia mo;rougamo;pastry stuffed with pork;chinese hamburger|naan 100, pork 85, oil 3|
Cumin beef roujiamo|pastry stuffed with cumin beef;cumin lamb roujiamo;cumin beef burger|naan 100, beef 80, oil 10|
Lamb paomo|yang rou pao mo;pita bread soaked in lamb soup;pita bread soaked in beef and lamb soup|naan 130, lamb 80, glass 15, broth 450, oil 10|some of the broth
Big plate chicken|da pan ji;dapanji|chicken 180, potato 150, pepper 50, wide 120, oil 20, soy 15|the sauce
Dumplings in chilli oil and vinegar|sour soup dumplings;suan tang shui jiao;beef dumplings in xi'an style;lamb dumplings in xi'an style;lamb dumplings in xian style;beef dumplings in xian style|wrapper 150, lmince 90, oil 15, soy 20, veg 30|the sour soup
Boiled pork and chive dumplings|shui jiao;pork dumplings;chives and pork dumplings|wrapper 150, pmince 90, veg 50, soy 10|the dipping sauce
Wontons in chilli oil|hong you chao shou;red oil wontons;spicy wontons|wrapper 90, pmince 60, oil 15, soy 15, sugar 4|about half the chilli oil
Chongqing noodles|chongqing xiao mian;spicy noodles|egg_noodle 280, pmince 40, oil 22, peanut 8, veg 40, broth 150|the soup and the oil on it
Dan dan noodles|dan dan mian;tantan noodles|egg_noodle 260, pmince 50, tahini 15, oil 18, veg 30, soy 15|some of the sauce
Zhajiangmian|zha jiang mian;fried sauce noodles|egg_noodle 300, pmince 60, oil 12, soy 20, sugar 4, cucumber 40|
Boiled fish in chilli oil|shui zhu yu;water boiled fish;sichuan boiled fish|white_fish 180, sprouts 120, oil 25, starch 8|nearly all the oil it's served in: about 25 g comes out on the fish
Boiled beef in chilli oil|shui zhu niu rou;water boiled beef|beef 150, veg 120, oil 25, starch 8|nearly all the oil it's served in: about 25 g comes out on the beef
Fish with pickled mustard greens|suan cai yu;sour cabbage fish;pickled fish|white_fish 180, veg 120, broth 250, oil 15, starch 8|the soup
Mapo tofu|ma po dou fu;mapo doufu|tofu 250, pmince 40, oil 20, starch 5, soy 10|the red oil at the edge
Kung pao chicken|gong bao ji ding;gongbao chicken|chicken 160, peanut 20, pepper 60, oil 20, sugar 8, soy 15, starch 6|
Chongqing chilli chicken|la zi ji;laziji;dry chilli chicken|skin_chicken 180, oil 20, starch 15|the dried chillies
Twice-cooked pork|hui guo rou|belly 110, veg 70, pepper 30, oil 10, soy 10, sugar 3|the oil on the plate
Cumin lamb|zi ran yang rou|lamb 150, onion 50, oil 18, soy 8|
Dry pot|mala xiang guo;ma la xiang guo;gan guo|beef 80, prawn 40, potato 80, veg 120, tofu 50, oil 35|the oil and chillies at the bottom
Malatang|ma la tang;spicy hotpot soup|beef 70, tofu 60, glass 25, veg 150, meatball 30, oil 15, tahini 15, broth 350|most of the soup
Sweet and sour pork|gu lao rou;guo bao rou|pork 130, flour 30, oil 22, sugar 30, pepper 60|
Xinjiang lamb noodles|laghman;ban mian;guo you rou ban mian|pulled 330, lamb 80, pepper 60, tomato 60, oil 20|the sauce at the bottom
Yangzhou fried rice|yeung chow fried rice;special fried rice|rice 330, egg 60, pork 30, prawn 30, oil 18, veg 20|
Beef chow fun|dry fried beef ho fun;gon chow ngau ho;beef hor fun|rn 330, beef 90, sprouts 60, oil 30, soy 20|some of the oil
Wonton noodle soup|wonton min;won ton mee|egg_noodle 180, wrapper 40, prawn 60, broth 400, veg 40, oil 4|the broth
Roast duck rice|siu aap faan;roast duck on rice|rice 300, duck 130, veg 60, soy 15, sugar 3|
Barbecue pork rice|char siu rice;char siu faan;bbq pork on rice|rice 300, pork 120, sugar 10, soy 15, veg 60|
Hainanese chicken rice|hainan chicken rice;khao man gai;chicken rice|rice 280, skin_chicken 140, oil 14, cucumber 40, soy 15|
Congee with pork and century egg|pi dan shou rou zhou;jook;rice porridge|rice 180, pork 40, egg 30, oil 3, broth 250|`,
  Korean: `
Korean barbecue, beef|galbi;korean bbq beef;wagyu bbq|rib 180, oil 5, sugar 6, soy 10|the fat that renders onto the grill
Korean barbecue, pork belly|samgyeopsal;korean bbq pork|belly 170, oil 4, goch 10|the fat that renders onto the grill
Bulgogi on rice|bulgogi deopbap;bulgogi rice bowl|rice 280, beef 130, sugar 10, soy 15, oil 10, onion 40|
Spicy pork on rice|jeyuk deopbap;jeyuk bokkeum;spicy pork bulgogi|rice 280, pork 140, goch 25, sugar 6, oil 12, onion 50|
Dak galbi|dakgalbi;spicy stir fried chicken|chicken 180, tteok 60, goch 30, veg 100, oil 12, sugar 5|
Bibimbap|dolsot bibimbap;stone bowl bibimbap|rice 280, beef 60, fegg 55, spinach 40, carrot 30, sprouts 40, goch 25, oil 15|
Kimchi jjigae|kimchi stew|kimchi 150, belly 60, tofu 80, broth 250, oil 5|some of the broth
Sundubu jjigae|soft tofu stew;soondubu|tofu 220, prawn 30, mussel 20, egg 50, oil 10, broth 200|some of the broth
Army stew|budae jjigae;budae jigae|spam 80, meatball 30, kimchi 80, ramen 120, tofu 50, broth 300, oil 4|most of the broth
Pork bone soup|gamjatang;gamja tang;haejangguk|pork 170, potato 120, veg 80, broth 350, oil 6|the bones and some of the broth
Spicy beef soup|yukgaejang|beef 90, sprouts 80, veg 60, egg 25, oil 12, broth 350|some of the broth
Ox bone soup|seolleongtang;sullungtang;gomtang|brisket 90, egg_noodle 60, broth 450, oil 4|some of the broth
Short rib soup|galbitang|rib 130, glass 15, broth 450|the bones and some of the broth
Ginseng chicken soup|samgyetang|skin_chicken 250, rice 120, broth 400|the bones and some of the broth
Jajangmyeon|black bean noodles;jjajangmyeon|egg_noodle 330, pork 50, onion 80, oil 20, starch 8, sugar 8|the sauce left in the bowl
Jjamppong|spicy seafood noodle soup;champon korean|egg_noodle 300, squid 50, mussel 30, prawn 30, veg 80, oil 15, broth 400|most of the soup
Naengmyeon, bibim|bibim naengmyeon;spicy cold noodles|soba 300, goch 35, sugar 12, egg 28, beef 25, cucumber 40, oil 6|
Naengmyeon, mul|mul naengmyeon;cold buckwheat noodles|soba 300, egg 28, beef 30, cucumber 40, broth 350, sugar 6|most of the broth
Korean fried chicken, plain|huraideu;original korean fried chicken;crispy korean fried chicken|skin_chicken 220, flour 35, oil 22|
Korean fried chicken, yangnyeom|yangnyeom chicken;sweet spicy korean fried chicken;gochujang fried chicken|skin_chicken 220, flour 35, oil 22, goch 20, sugar 25|sauce left in the box
Tteokbokki|dukbokki;topokki;spicy rice cakes|tteok 250, fishcake 50, goch 30, sugar 12, egg 25|some of the sauce
Japchae|chapchae;glass noodles with beef|glass 60, beef 40, spinach 40, carrot 30, oil 15, sugar 8, soy 15|
Kimbap|gimbap;korean rice roll|rice 200, egg 30, beef 30, spinach 20, carrot 20, oil 6|
Seafood pancake|haemul pajeon;pajeon|flour 90, prawn 40, squid 40, egg 40, oil 30, veg 60|
Bossam|boiled pork wraps|belly 120, pork 60, kimchi 80, veg 40|`,
  Japanese: `
Ramen, tonkotsu|tonkotsu;hakata ramen;pork bone ramen|ramen 230, belly 50, egg 50, broth 350, oil 22, veg 20|about two thirds of the broth, which holds most of the fat
Ramen, shoyu|shoyu ramen;tokyo ramen|ramen 230, pork 50, egg 50, broth 350, oil 12, soy 20, veg 30|about two thirds of the broth
Ramen, miso|miso ramen;sapporo ramen|ramen 230, pmince 40, pork 30, egg 50, miso 30, sprouts 60, broth 320, oil 15|about two thirds of the broth
Tantanmen|tan tan men;tantan ramen|ramen 230, pmince 60, tahini 25, oil 18, broth 320, veg 40|about two thirds of the broth
Tsukemen|dipping ramen;dipping noodles|ramen 320, belly 50, egg 50, broth 150, oil 15|most of the dipping broth
Udon, tempura|tempura udon|udon 280, prawn 50, flour 25, oil 14, broth 350, soy 20|most of the broth
Cold soba|zaru soba;mori soba|soba 300, soy 25, sugar 4|most of the dipping sauce
Yakisoba|fried soba noodles|ramen 250, pork 50, veg 70, oil 18, sugar 8|
Gyudon|beef bowl;beef don|rice 280, beef 100, onion 50, oil 10, sugar 8, soy 15|
Oyakodon|chicken and egg bowl;oyako don|rice 280, chicken 100, egg 90, onion 40, sugar 8, soy 15|
Katsudon|pork katsu don|rice 280, loin 110, flour 30, oil 18, egg 75, onion 30, sugar 6|
Chicken katsu curry|katsu curry;tonkatsu curry|rice 300, breast 130, flour 30, oil 20, curry 30, potato 50, carrot 30|
Tonkatsu set|tonkatsu teishoku;pork katsu set|loin 140, flour 35, oil 22, rice 200, veg 80, miso 12, sugar 6|
Chicken karaage don|karaage don;karaage rice bowl|rice 280, chicken 140, starch 25, oil 18, mayo 15|
Teriyaki chicken don|teriyaki chicken bowl;teriyaki don|rice 280, skin_chicken 130, sugar 12, soy 20, oil 6|
Eel on rice|unadon;unagi don;unaju|rice 280, eel 120, sugar 8, soy 10|
Salmon don|salmon donburi;salmon sashimi don|rice 280, salmon 120, soy 12|some of the soy sauce
Okonomiyaki|osaka pancake;savoury japanese pancake|flour 70, egg 60, veg 150, belly 50, oil 12, mayo 20, sugar 10|
Takoyaki|octopus balls|flour 50, squid 40, egg 25, oil 14, mayo 15, sugar 6|
Sukiyaki|beef sukiyaki|beef 130, tofu 80, glass 15, veg 150, egg 50, sugar 15, soy 30, oil 12|the broth`,
  Indian: `
Butter chicken|murgh makhani|chicken 160, tomato 90, cream 35, butter 15, oil 10, sugar 4, cashew 8|some of the gravy
Chicken tikka masala|tikka masala|chicken 160, tomato 90, cream 25, oil 18, onion 50, yog 20|some of the gravy
Chicken korma|korma;shahi korma|chicken 160, cream 40, cashew 15, oil 15, onion 50, yog 30|some of the gravy
Chicken vindaloo|vindaloo;pork vindaloo|chicken 160, potato 40, onion 60, tomato 40, oil 18|some of the gravy
Chicken chettinad|chettinad chicken;pepper chicken curry|chicken 170, onion 60, tomato 40, oil 20, coco 20|some of the gravy
Lamb rogan josh|rogan josh;mutton rogan josh|lamb 160, onion 50, yog 40, tomato 40, oil 20|some of the gravy
Lamb saag|saag gosht;saag lamb;palak gosht|lamb 150, spinach 130, onion 40, oil 20, cream 10|
Goat curry|mutton curry;goat masala;bhuna gosht|lamb 150, onion 70, tomato 50, oil 22|the bones and some of the gravy
Nihari|nalli nihari;beef nihari|shin 170, oil 28, flour 10, onion 20, broth 180|the oil on top and some of the gravy
Haleem|hyderabadi haleem|lamb 100, lentil 120, flour 20, oil 20, onion 30|
Keema matar|keema;minced lamb curry|lmince 160, onion 50, tomato 40, oil 18, chick 30|
Fish curry, Indian|goan fish curry;kerala fish curry;meen curry|white_fish 170, coco 80, onion 40, tomato 30, oil 12|some of the gravy
Palak paneer|saag paneer|paneer 100, spinach 150, onion 30, oil 15, cream 15|
Paneer butter masala|paneer makhani;shahi paneer|paneer 120, tomato 90, cream 35, butter 15, oil 8, cashew 10|some of the gravy
Dal makhani|black dal;makhani dal|lentil 200, butter 15, cream 20, oil 6, tomato 30|
Dal tadka|yellow dal;tarka dal;dal fry|lentil 200, oil 12, onion 20, tomato 20|
Chole bhature|chana bhatura;chole bhatura|chick 180, onion 40, tomato 40, oil 35, flour 90, yog 15|
Tandoori chicken, half|tandoori chicken;tandoori murgh|skin_chicken 200, yog 25, oil 8|the bones
Chicken biryani|hyderabadi biryani;dum biryani|rice 310, chicken 120, onion 40, yog 20, oil 20|
Masala dosa|dosa, masala;dosa with potato|dosab 160, potato 120, oil 15, cocochut 40, lentil 40|some of the sambar and chutney
Uttapam|onion uttapam;oothappam|dosab 200, onion 40, oil 12, cocochut 40, lentil 40|some of the sambar and chutney
Chicken 65|chilli chicken indian;chicken sixty five|chicken 170, starch 18, oil 20, yog 15|
Pav bhaji|pau bhaji|naan 110, potato 150, tomato 60, butter 25, onion 30|`,
  Thai: `
Pad thai, chicken|pad thai;phad thai|rn 260, chicken 80, egg 45, sprouts 50, peanut 15, oil 28, sugar 20, fishs 15|
Pad see ew, chicken|pad see ew;phat si io|rn 300, chicken 90, egg 45, veg 70, oil 28, sugar 10, soy 20|
Pad kra pao, chicken, with rice|pad kra pao;pad krapow;thai basil chicken with rice;pad krapow moo|rice 270, chicken 120, fegg 55, oil 17, sugar 5, pepper 30, fishs 10|
Green curry, chicken|thai green curry;gaeng keow wan|chicken 120, coco 180, eggplant 60, oil 6, sugar 8, fishs 12|about a third of the sauce
Red curry, Thai|thai red curry;gaeng daeng|chicken 120, coco 180, pepper 50, oil 6, sugar 8, fishs 12|about a third of the sauce
Panang curry|phanaeng;penang curry thai|beef 130, coco 130, peanut 12, oil 6, sugar 10, fishs 10|some of the sauce
Massaman curry, beef|massaman;matsaman curry|brisket 130, coco 150, potato 90, peanut 15, oil 8, sugar 12|about a third of the sauce
Khao soi|chiang mai curry noodles;northern thai curry noodles|egg_noodle 230, skin_chicken 110, coco 170, oil 15, sugar 6, onion 20|about half the soup
Thai boat noodles|boat noodles;kuay teow reua|rn 180, beef 50, meatball 30, broth 250, sugar 4, oil 6|some of the broth
Tom yum goong|tom yum;tom yum soup|prawn 90, broth 350, veg 50, tomato 30, coco 30, fishs 12|the soup they don't drink
Tom kha gai|tom kha;chicken coconut soup|chicken 90, coco 170, broth 180, veg 40, fishs 12, sugar 4|the soup they don't drink
Larb|laab;larb gai;larb moo|pmince 170, rice 15, onion 25, veg 40, fishs 15, sugar 3|
Crying tiger|thai grilled beef;suea rong hai|steak 180, oil 5, rice 5, fishs 15, sugar 4|
Thai grilled chicken|gai yang;kai yang|skin_chicken 220, sugar 8, fishs 10, oil 4|the bones
Thai beef salad|yum nua;yam neua|steak 140, veg 60, cucumber 50, onion 20, fishs 15, sugar 6|the dressing
Som tam|green papaya salad;papaya salad|papaya 160, peanut 15, tomato 30, sugar 14, fishs 15|the dressing
Thai fried rice|khao pad;pineapple fried rice|rice 320, chicken 80, egg 45, oil 20, veg 30, fishs 10|`,
  Vietnamese: `
Pho, beef|pho;pho bo;beef pho;pho tai;rare beef pho|rn 260, beef 90, broth 500, sprouts 40, veg 20, oil 5, sugar 3|most of the broth
Pho, chicken|pho ga;chicken pho|rn 260, chicken 90, broth 500, sprouts 40, veg 20, oil 4|most of the broth
Bun bo Hue|hue beef noodle soup;spicy hue noodles|rn 260, shin 70, pork 40, broth 450, oil 12, veg 40|most of the broth
Beef stew, Vietnamese|bo kho;banh mi bo kho|brisket 150, carrot 70, broth 250, oil 10, starch 5|some of the broth
Vermicelli with grilled pork|bun thit nuong;vermicelli bowl;bun thit nuong cha gio|rn 250, pork 110, veg 60, cucumber 30, peanut 10, nuoc 60, sugar 6, oil 10|some of the dressing
Bun cha|hanoi grilled pork and noodles|rn 250, pork 80, meatball 50, nuoc 100, veg 50, oil 4|most of the dipping broth
Com tam, grilled pork chop|com tam;broken rice;com tam suon|rice 300, pork 140, fegg 50, sugar 8, oil 10, nuoc 30, veg 30|
Shaking beef|bo luc lac;shaken beef|steak 170, oil 18, onion 40, veg 50, soy 15, sugar 5|
Banh xeo|vietnamese crepe;crispy pancake vietnamese|flour 70, coco 50, pork 50, prawn 50, sprouts 100, oil 30, nuoc 30|
Banh mi, pork|banh mi;pork roll;vietnamese roll|naan 110, pork 70, mayo 15, cucumber 30, carrot 30, oil 4|
Salt and pepper squid|muc rang muoi;salt pepper calamari|squid 170, starch 25, oil 20|`,
  'Malaysian, Indonesian and Singaporean': `
Ayam penyet|smashed fried chicken;ayam goreng penyet;nasi ayam penyet|skin_chicken 170, oil 15, ftofu 50, tempeh 45, sambal 25, cucumber 30|the bones and some of the sambal
Ayam bakar|indonesian grilled chicken|skin_chicken 170, kecap 15, oil 8, ftofu 50, tempeh 45, sambal 25|the bones and some of the sambal
Bebek penyet|smashed fried duck;bebek goreng;indonesian fried duck|duck 160, oil 15, ftofu 50, tempeh 45, sambal 25|the bones
Iga bakar|grilled beef ribs indonesian;iga penyet|rib 150, kecap 15, oil 6, ftofu 50, tempeh 45, sambal 25|the bones
Nasi padang with rendang|nasi padang;nasi kapau rendang;rendang rice plate|rice 280, brisket 110, coco 60, egg 50, spinach 60, oil 15, sambal 20|
Beef rendang|rendang daging;rendang|brisket 125, coco 80, oil 6, sugar 4|
Nasi goreng, chicken|nasi goreng;indonesian fried rice|rice 320, chicken 70, fegg 55, oil 22, sugar 8, soy 10|
Mie goreng, chicken|mie goreng;mi goreng restaurant|egg_noodle 300, chicken 70, egg 45, veg 50, oil 24, sugar 10|
Satay, chicken, with peanut sauce|sate ayam;sate madura;chicken satay|chicken 130, peanut 25, coco 30, sugar 10, oil 5|some of the peanut sauce
Gado-gado|gado gado;indonesian salad|lontong 100, tofu 60, tempeh 50, egg 50, potato 60, sprouts 60, peanut 40, coco 20, sugar 10, oil 8|some of the peanut sauce
Bakso|bakso malang;indonesian meatball soup|meatball 130, egg_noodle 120, tofu 30, broth 400, oil 4|most of the broth
Soto ayam|indonesian chicken soup|chicken 90, rn 80, egg 50, sprouts 40, potato 30, broth 350, oil 8|some of the broth
Soto betawi|coconut beef soup;jakarta beef soup|beef 110, coco 130, potato 60, tomato 30, broth 200, oil 6|about half the soup
Nasi lemak|nasi lemak ayam;coconut rice with sambal|rice 250, coco 50, skin_chicken 120, egg 50, peanut 15, sambal 40, flour 10, oil 8|
Laksa, curry|laksa;curry laksa;curry mee|egg_noodle 150, rn 120, chicken 60, prawn 40, ftofu 40, coco 180, sprouts 40, oil 15, broth 200|about half the soup
Char kway teow|char kuey teow;ckt|rn 320, prawn 50, egg 50, pork 30, sprouts 50, oil 32, soy 20|
Hokkien mee, KL style|kl hokkien mee;dark hokkien noodles|egg_noodle 320, pork 50, prawn 40, veg 50, oil 30, soy 20|
Mee goreng mamak|mamak mee goreng|egg_noodle 300, chicken 50, egg 45, tofu 40, potato 40, oil 25, sugar 12|
Roti canai|roti prata;roti with curry|flour 75, oil 20, lentil 60, coco 20|some of the curry
Bak kut teh|pork rib tea|pork 180, broth 350, veg 40, tofu 30, oil 5|the bones and some of the broth`,
};
module.exports = { K, D };
