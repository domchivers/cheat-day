import XCTest
@testable import CheatDays

/// The AI's tags on a part pick the right entry in the food table: the general rule behind the #1000 Bread croissant's
/// cheese (natural, not processed) and its "tiramisu" cream cake bites (a cream sponge, not homemade tiramisu).
final class FoodMatchTests: XCTestCase {
    private func best(_ name: String, _ tags: [String]) -> String? { FoodTable.au.best(name, tags: tags)?.name }

    /// The owner's receipt, 22 Nov: the tables' swaps took the fat out of it and made other dishes of it.
    func testAReceiptsDishesArentSwappedForOthers() {
        let swaps: [(String, String)] = [
            ("Spicy lamb skewers, grilled", "Lamb, fillet, lean, grilled, no added fat"),
            ("Small lamb chops, grilled", "Lamb, loin chop, lean, grilled, no added fat"),
            ("Roasted tofu", "Ravioli filled with tofu, in tomato sauce, prepacked"),
            ("Tofu skin skewers, grilled", "Tofu, fried"),
            ("Grilled Changsha stinky tofu", "Tofu, salted and fermented (fuyu)"),
            ("Bean curd and enoki mushroom rolls", "Tofu, fried"),
            ("Grilled yam pasta (sweet potato starch sheet)", "Rice noodles, cooked")]
        for (said, entry) in swaps { XCTAssertTrue(FoodReference.differentDish(said, entry), said) }
        let same: [(String, String)] = [
            ("Lamb fillet skewers, lean", "Lamb, fillet, lean, grilled, no added fat"),
            ("Lamb souvlaki", "Lamb, kebab, marinated, cooked, added fat"),
            ("Pork ribs, roasted", "Pork, spareribs, separable lean and fat, roasted"),
            ("Tofu, firm, baked cubes", "Tofu, firm, baked"),
            ("Onion, chopped", "Onion, brown, raw")]
        for (said, entry) in same { XCTAssertFalse(FoodReference.differentDish(said, entry), said) }
        XCTAssertNil(Sanity.range("Bean curd and enoki mushroom rolls, grilled"), "not bread")
    }

    func testABackupModelsCardIsntHeldTo() {
        let part: JSON = ["name": "Lamb skewers", "grams": 250.0, "kcal": 400.0]
        let e: JSON = ["parts": [part] as [JSON]]
        XCTAssertTrue(Assistant.roughCard(["via": "Gemini (Claude didn't answer)", "estimate": e] as JSON))
        XCTAssertFalse(Assistant.roughCard(["via": "Claude", "estimate": e] as JSON))
        var weighed: JSON = part
        weighed["locked"] = true
        let set: JSON = ["parts": [weighed] as [JSON]]
        XCTAssertFalse(Assistant.roughCard(["via": "Gemini (Claude didn't answer)", "estimate": set] as JSON), "their weight stands")
        let named: JSON = ["shop": "Noodle & BBQ", "parts": [["name": "Grilled yam pasta (sweet potato starch sheet)", "grams": 50.0, "kcal": 68.0] as JSON] as [JSON]]
        XCTAssertEqual(str(list(Assistant.tidied(named, said: "half", photos: true)["parts"]).first?["name"]), "Grilled yam pasta (sweet potato starch sheet)")
    }

    /// Weighed plates, 17 Nov: baked tofu cubes went to fried tofu and grilled chicken tenders to breaded ones.
    func testCookedAnotherWayIsntFriedOrBreaded() {
        for (name, tags) in [("Tofu, firm, baked cubes", ["baked"]), ("Chicken tenders, grilled with BBQ glaze", ["grilled"])] {
            for table in [FoodTable.au, .us] {
                let got = table.best(name, tags: tags)?.name.lowercased() ?? ""
                XCTAssertFalse(got.contains("fried") || got.contains("breaded") || got.contains("battered"), "\(name) → \(got)")
            }
        }
    }

    /// "Couscous salad with herbs" was counted as a yoghurt sauce for salads; table-style names still match.
    func testAnEntryForAnotherFoodIsntIt() {
        XCTAssertFalse(Assistant.sameFood("Couscous salad with herbs", "Yogurt-cream sauce with herbs for salad"))
        XCTAssertTrue(Assistant.sameFood("Bacon, rashers, grilled crisp", "Pork, cured, bacon, pre-sliced, cooked, pan-fried"))
        XCTAssertTrue(Assistant.sameFood("Black lentils, boiled", "Lentils, mature seeds, cooked, boiled, without salt"))
        XCTAssertTrue(Assistant.sameFood("Chicken breast, raw", "Chicken, breast, lean flesh, raw"))
        XCTAssertTrue(Assistant.sameFood("Chicken biryani", "Biryani with chicken"))
        XCTAssertTrue(Assistant.sameFood("Potato, roasted", "Potatoes, Russet, flesh and skin, baked"))
        XCTAssertTrue(Assistant.sameFood("Caesar dressing", "Salad dressing, caesar dressing, regular"))
    }

    func testUnqualifiedCheeseOnABakeryItemIsNaturalCheddar() {
        XCTAssertEqual(best("Cheese, melted", ["bought", "cooked"]), "Cheese, cheddar, natural, regular fat")
        XCTAssertEqual(best("Melted cheese", ["bought"]), "Cheese, cheddar, natural, regular fat")
        XCTAssertEqual(best("Cheese", ["processed"]), "Cheese, cheddar, processed, regular fat", "a processed slice when that's what it is")
    }

    func testCreamCakeIsACreamSponge() {
        XCTAssertEqual(best("Cream cake", ["bought", "filled"]), "Cake, sponge, filled with cream &/or jam & fruit")
        XCTAssertEqual(best("Tiramisu cream cake bites (4 pieces)", ["bought", "filled"]), "Cake, sponge, filled with cream &/or jam & fruit")
        XCTAssertEqual(best("Tiramisu", ["homemade"]), "Tiramisu, coffee, homemade", "real tiramisu stays tiramisu")
    }

    func testCookedChickenWithSkinOnIsAWithSkinEntry() {
        let found = best("Cooked chicken, skin on", ["cooked", "skin on"]) ?? ""
        XCTAssertTrue(found.contains("skin & fat"), found)
        XCTAssertFalse(found.hasPrefix("Chicken, skin"), "the chicken, not the skin on its own")
        XCTAssertEqual(best("Chicken thigh, roasted, skin on", ["cooked", "baked", "skin on"]), "Chicken, thigh, lean flesh, skin & fat, baked, no added fat")
        XCTAssertEqual(best("Chicken breast, grilled", ["cooked", "grilled", "skin off"]), "Chicken, breast, lean flesh, grilled, no added fat")
    }

    func testTheEverydayNamesFromThatPlateMatch() {
        XCTAssertEqual(best("Kabana sausage", []), "Kabana or cabanossi")
        XCTAssertEqual(best("Croissant pastry", ["bought"]), "Croissant, plain")
        XCTAssertEqual(best("Potato, boiled", ["cooked", "boiled"]), FoodTable.au.find("Potato, boiled")?.name, "tags agreeing with find change nothing")
    }

    func testChangeOffersTheMatchFirstThenItsKind() {
        let matched = "Cake, sponge, filled with cream &/or jam & fruit"
        let options = FoodTable.au.alternatives("Tiramisu cream cake", tags: ["bought", "filled"], matched: matched).map(\.name)
        XCTAssertEqual(options.first, matched)
        XCTAssertEqual(options.count, 4)
        XCTAssertEqual(Set(options).count, 4, "no repeats")
    }

    func testNoTagsIsFindUnchanged() {
        for n in ["Olive oil", "Chicken breast", "Cheese", "Basmati rice, cooked"] { XCTAssertEqual(best(n, []), FoodTable.au.find(n)?.name, n) }
    }

    func testTagsAndShopItemsAreRead() {
        XCTAssertEqual(Assistant.tags(["tags": "Bought, natural , skin on"]), ["bought", "natural", "skin on"])
        // as Sonnet really wrote them for the #1000 Bread plate
        XCTAssertEqual(Assistant.tags(["tags": "bought, bakery, processed meat, cooked (baked), filling"]), ["bought", "processed", "cooked", "baked"])
        let items = Assistant.shopItems("Kabana croissant x1; Tiramisu cream cake bites x4")
        XCTAssertEqual(items.map(\.name), ["Kabana croissant", "Tiramisu cream cake bites"])
        XCTAssertEqual(items.map(\.count), [1, 4])
        XCTAssertTrue(Assistant.shopItems("").isEmpty)
    }

    func testAShopsPlateIsCheckedAndItsNameKeptOffTheParts() {
        // the 1.0.71 screenshot: "your numbers" with none given, and "#1000 Bread kabana croissant" judged as bread
        let e: JSON = ["shop": "#1000 Bread", "parts": [
            ["name": "#1000 Bread kabana croissant", "numbers_from": "them"],
            ["name": "Tiramisu cream cake bites (#1000 Bread)", "numbers_from": "estimate"],
            ["name": "#1000 Bread's kabana", "numbers_from": "them"]]]
        let parts = list(Assistant.tidied(e, said: "Kabana croissant and tiramisu cream cake bites from #1000 bread", photos: true)["parts"])
        XCTAssertEqual(parts.map { str($0["name"]) }, ["Kabana croissant", "Tiramisu cream cake bites", "Kabana"])
        XCTAssertEqual(parts.map { str($0["numbers_from"]) }, ["estimate", "estimate", "estimate"], "the 1000 in the shop's name isn't a number they gave")
        let given = list(Assistant.tidied(["parts": [["name": "Toast", "numbers_from": "them"]]], said: "toast, 180 kcal", photos: false)["parts"])
        XCTAssertEqual(str(given.first?["numbers_from"]), "them")
    }

    func testPastFoodsAreFoundAndTheirNumbersKept() {
        let said = Set(FoodTable.words("croissant from the bakery again").filter { $0.count >= 4 })
        XCTAssertTrue(Assistant.soundsLike("Croissant", said), "a short name by its one long word")
        XCTAssertTrue(Assistant.soundsLike("Kabana croissant", said))
        XCTAssertFalse(Assistant.soundsLike("Chicken and rice bowl", said))
        let again = list(Assistant.tidied(["parts": [["name": "Porridge", "numbers_from": "them"]]], said: "same breakfast as yesterday", photos: false)["parts"])
        XCTAssertEqual(str(again.first?["numbers_from"]), "them", "yesterday's logged numbers are theirs")
    }

    func testMinusAndPlusLandOnRoundNumbers() {
        XCTAssertEqual(AssistantView.step(100, by: -10, min: 10), 90)
        XCTAssertEqual(AssistantView.step(97, by: -10, min: 10), 90, "off a step: down to the round one below")
        XCTAssertEqual(AssistantView.step(97, by: 10, min: 10), 100)
        XCTAssertEqual(AssistantView.step(130, by: 10, min: 10), 140)
        XCTAssertEqual(AssistantView.step(45, by: -5, min: 5), 40)
        XCTAssertEqual(AssistantView.step(10, by: -10, min: 10), 10, "never below the smallest step")
        XCTAssertEqual(AssistantView.step(89, by: -10, min: 10), 80, "a plate at 89% after rounding goes to 80")
    }

    func testTheTrailSaysWhatWasChecked() {
        let e: JSON = ["shop": "#1000 Bread", "shop_items": "Kabana croissant x1", "parts": [["src": "afcd"], ["src": "afcd"], ["src": "ai"]]]
        XCTAssertEqual(Assistant.trail(e, shopFound: false), ["2 of 3 parts checked against the food database", "#1000 Bread doesn't publish its numbers"])
        var mine = e; mine["shopNote"] = "#1000 Bread's own published numbers"
        XCTAssertEqual(Assistant.trail(mine, shopFound: true), ["#1000 Bread's own published numbers"])
    }

    func testAChangedAIEstimateIsLoggedAsACorrection() {
        let item: JSON = ["name": "Kabana croissant", "source": "claude", "shop": "#1000 Bread", "kcalPer100": 300.0, "kcal": 360, "aiGrams": 120.0, "aiKcal": 360.0]
        let op = Store.correction(item, newKcal: 240)
        let row = dict(op?["row"])
        XCTAssertEqual(str(op?["type"]), "correction")
        XCTAssertEqual(num(row["aiGrams"]), 120)
        XCTAssertEqual(num(row["grams"]), 80)
        XCTAssertEqual(str(row["shop"]), "#1000 Bread")
        XCTAssertNil(Store.correction(item, newKcal: 360), "nothing changed")
        XCTAssertNil(Store.correction(["name": "Toast", "source": "manual", "kcal": 200], newKcal: 100), "only AI estimates")
    }

    // Rock Pho's rare beef and brisket pho, 7 Nov: 793 kcal on the card, about 600 really

    /// 26 Nov: "Cold noodles, boiled" (naengmyeon) was checked as boiled soba, 240 kcal where the AI's 287 fit.
    func testColdNoodlesArentSoba() {
        XCTAssertTrue(Assistant.otherNoodle("Cold noodles, boiled", "Noodle, soba, boiled, drained"))
        XCTAssertFalse(Assistant.sameFood("Cold noodles, boiled", "Noodle, soba, boiled, drained"))
        // a kind that's theirs still matches
        XCTAssertFalse(Assistant.otherNoodle("Egg noodles, dried", "Noodle, wheat with egg, plain, boiled, no added fat"))
        XCTAssertFalse(Assistant.otherNoodle("Pho noodles", "Noodle, rice stick, boiled, drained"))
        XCTAssertFalse(Assistant.otherNoodle("Rice noodles, boiled", "Noodle, rice stick, boiled, drained"))
        XCTAssertFalse(Assistant.otherNoodle("Naengmyeon noodles, boiled", "Noodles, buckwheat, boiled"))
        // an entry naming no kind is any noodle
        XCTAssertFalse(Assistant.otherNoodle("Cold noodles, boiled", "Noodles, boiled"))
    }

    /// 26 Nov, their own naengmyeon: the table made the thin wheat noodles instant (15.5 g fat) and the poached chicken
    /// a homemade chicken burger (4.9 g protein in 40 g), 529 kcal where the AI's 461 fit.
    func testHomeNaengmyeonsPartsStayThemselves() {
        XCTAssertTrue(Assistant.otherNoodle("Thin wheat noodles, boiled", "Noodle, wheat, instant, unflavoured, boiled, drained"))
        XCTAssertFalse(Assistant.otherNoodle("Instant noodles, boiled", "Noodle, wheat, instant, unflavoured, boiled, drained"))
        XCTAssertTrue(FoodReference.differentDish("Chicken, shredded, poached", "Chicken burger, homemade"))
        XCTAssertFalse(FoodReference.differentDish("Chicken burger", "Chicken burger, homemade"))
        XCTAssertFalse(FoodReference.differentDish("Chicken breast, poached", "Chicken, breast, lean flesh, boiled"))
    }

    func testPhoNoodlesStayRiceNoodles() {
        // "plain" matched egg noodles one tag better: 166 kcal and 7.5 g protein a 100 g, not 119 and 2.5
        XCTAssertEqual(best("Rice noodles, boiled", ["bought", "boiled", "plain"]), "Noodle, rice stick, boiled, drained")
        XCTAssertEqual(best("Pho noodles", ["boiled"]), "Noodle, rice stick, boiled, drained")
        XCTAssertNil(FoodTable.au.find("Dried flat rice noodles (banh pho), uncooked"), "dried noodles aren't boiled ones")
    }

    func testRareBeefIsALeanCutNotMince() {
        for n in ["Rare beef", "Beef, rare", "Rare beef, cooked in the broth"] {
            let f = FoodTable.au.best(n, tags: ["raw"])
            XCTAssertLessThanOrEqual(f?.kcal ?? 999, 140, n)
            XCTAssertFalse(f?.name.contains("mince") ?? true, n)
        }
        XCTAssertEqual(Sanity.range("Rare beef")?.label, "rare lean beef")
    }

    func testAMatchThatFailsTheChecksIsSwappedAndSaysSo() {
        // the egg noodles the pho was first given (alternatives starts with the entry it's told was matched)
        let egg = FoodTable.au.alternatives("Rice noodles, boiled", tags: [], matched: "Noodle, wheat with egg, plain, boiled, no added fat")[0]
        XCTAssertEqual(egg.kcal, 166)
        let part = Assistant.checked(["name": "Rice noodles, boiled", "grams": 200, "tags": "boiled"], kcal100: egg.kcal, p100: egg.p, c100: egg.c, f100: egg.f, source: "afcd", match: egg.name)
        let fixed = Assistant.rematched(part, from: egg, table: .au)
        XCTAssertEqual(str(fixed?["match"]), "Noodle, rice stick, boiled, drained")
        XCTAssertEqual(num(fixed?["kcal"]), 238)
        XCTAssertTrue(str(fixed?["swapped"]).contains("changed to Noodle, rice stick"), str(fixed?["swapped"]))
        let rice = FoodTable.au.find("Rice noodles, boiled")!
        XCTAssertNil(Assistant.rematched(Assistant.checked(part, kcal100: rice.kcal, p100: rice.p, c100: rice.c, f100: rice.f, source: "afcd", match: rice.name), from: rice, table: .au), "a good match stays")
        XCTAssertTrue(Assistant.trail(["parts": [fixed!]], shopFound: false).contains(str(fixed?["swapped"])), "the swap is said under the reply")
    }

    /// 28 Nov: the steak (food table) and the salsa (their recipe) both had ticks under "1 of 2 parts checked".
    func testTheCheckedLineCountsEveryTick() {
        XCTAssertEqual(Assistant.checkedLine([["src": "afcd"], ["src": "them"]]), "2 of 2 parts checked: 1 against the food database, 1 from what you told me")
        XCTAssertEqual(Assistant.checkedLine([["src": "afcd"], ["src": "label"], ["src": "web"], ["src": "ai"]]), "3 of 4 parts checked: 1 against the food database, 1 from its label, 1 found online")
        XCTAssertEqual(Assistant.checkedLine([["src": "afcd"], ["src": "usda"]]), "2 of 2 parts checked against the food database", "all from the tables reads as before")
        XCTAssertNil(Assistant.checkedLine([["src": "ai"]]))
    }

    func testAPartWithAWarningIsNeverCountedAsChecked() {
        let plate = Assistant.sane(["parts": [
            ["name": "Rice noodles, boiled", "grams": 200, "kcal": 332, "protein_g": 15, "carbs_g": 60, "fat_g": 2, "src": "afcd"],
            ["name": "Bean sprouts", "grams": 50, "kcal": 11, "protein_g": 1.5, "carbs_g": 1, "fat_g": 0.1, "src": "afcd"],
        ] as [JSON]])
        XCTAssertFalse((plate["flags"] as? [String] ?? []).isEmpty)
        XCTAssertEqual(Assistant.checkedCount(list(plate["parts"])), 1)
        XCTAssertEqual(Assistant.trail(plate, shopFound: false).first, "1 of 2 parts checked against the food database")
    }

    func testBrothAndWholeSoupsHaveTheirOwnRanges() {
        XCTAssertEqual(Sanity.range("Beef broth")?.label, "broth")
        XCTAssertNotEqual(Sanity.range("Beef pho with rice noodles, soup")?.label, "cooked rice or pasta", "a whole pho isn't plain noodles")
        XCTAssertNil(Sanity.range("Bone broth"), "bone broth has more protein than a clear broth")
        XCTAssertEqual(Sanity.range("Chicken broth")?.label, "broth", "chicken broth isn't chicken")
    }

    func testTheirCorrectionsForFoodsLikeThisAreShownToTheAI() {
        let rows: [JSON] = [
            ["name": "Rice noodles, boiled", "plate": "Rare beef & brisket pho", "shop": "Rock Pho", "change": "grams", "from": 250, "to": 180],
            ["name": "Pho", "shop": "Rock Pho", "change": "grams", "aiGrams": 880.0, "grams": 700.0],
            ["name": "Cheese, melted", "plate": "Kabana croissant", "change": "match", "from": "Cheese, processed", "to": "Cheese, cheddar, natural, regular fat"],
            ["name": "Rice noodles, boiled", "plate": "Pho", "change": "regular", "from": 200, "to": 200],
        ]
        let text = Assistant.corrections(rows, text: "beef pho rice noodles")
        XCTAssertTrue(text.contains("Rice noodles, boiled (Rock Pho): you said 250 g, they made it 180 g"), text)
        XCTAssertTrue(text.contains("Pho (Rock Pho): you said 880 g, they later changed it to 700 g"), text)
        XCTAssertFalse(text.contains("Cheese"), "not a food like this one")
        XCTAssertFalse(text.contains("200 g"), "a regular size agrees with the estimate")
        XCTAssertEqual(Assistant.corrections(rows, text: "chicken salad"), "")
    }

    func testTheSideSauceOfferAndHowMuchWasEaten() {
        XCTAssertEqual(AssistantView.sauceFood("Hoisin sauce")?.name, "Sauce, hoi sin (hoisin), commercial")
        XCTAssertEqual(AssistantView.eaten.map { $0.share }, [0.25, 0.5, 0.75, 1])
        let props = dict(dict(dict(Assistant.schema["properties"])["estimate"])["properties"])
        XCTAssertNotNil(props["eaten_unsure"]); XCTAssertNotNil(props["side_sauce"])
    }

    /// Dishes no country table has: the US dish table (FNDDS), as tools/ai-test/tables.js finds them.
    func testDishesTableFindsDishes() {
        XCTAssertEqual(FoodTable.dishes.best("Chicken biryani", tags: [])?.name, "Biryani with chicken")
        XCTAssertEqual(FoodTable.dishes.best("Pad thai with chicken", tags: [])?.name, "Pad Thai with chicken")
        XCTAssertEqual(FoodTable.dishes.best("Chocolate cheesecake, baked", tags: [])?.name, "Cheesecake, chocolate")
        XCTAssertEqual(FoodTable.dishes.best("Bibimbap", tags: [])?.name, "Bibimbap, Korean")
        XCTAssertNil(FoodTable.dishes.best("Basque cheesecake, pandan", tags: []))   // not there: left as the AI's guess
        // a "with" after the dish doesn't make it another food
        XCTAssertEqual(FoodTable.dishes.best("Swedish meatballs", tags: [])?.name, "Swedish meatballs with cream or white sauce")
    }

    /// Meat off the spit at a Greek or kebab shop is the marinated, fatty kind, not a lean grilled cut: lamb gyros came
    /// out as lean lamb fillet (160 kcal per 100 g) and chicken gyros as a processed poultry doner (268).
    /// Hotpot's beef and lamb rolls are thin slices of fatty beef and lamb, not minced meat rolls or bread rolls.
    func testHotpotRollsAreFattySlices() {
        XCTAssertEqual(FoodReference.match("Beef and lamb hotpot rolls, boiled")?.name, "Beef and lamb hotpot slices")
        XCTAssertEqual(FoodReference.match("Beef hotpot rolls, boiled")?.name, "Beef hotpot slices")
        XCTAssertEqual(FoodReference.match("Lamb hotpot rolls")?.name, "Lamb hotpot slices")
        XCTAssertNil(FoodReference.match("Roast beef roll"))
        XCTAssertEqual(FoodReference.match("Beef rolls, thin sliced")?.name, "Beef hotpot slices", "the AI's name for them with no hotpot in it")
        XCTAssertNil(FoodReference.match("Beef roll sandwich"))
    }

    func testGyrosMeatIsTheMarinatedKind() {
        // checked first, before the tables: there, the "grilled" tag took the lamb back to a lean grilled fillet
        XCTAssertEqual(FoodReference.match("Lamb gyros meat, grilled")?.name, "Lamb gyros meat")
        XCTAssertEqual(FoodReference.match("Lamb gyros meat, grilled")?.kcal, 268)
        XCTAssertEqual(FoodReference.match("Chicken gyros meat, grilled")?.name, "Chicken gyros meat")
        XCTAssertEqual(FoodReference.match("Chicken souvlaki")?.kcal, 175)
        XCTAssertNil(FoodReference.match("Lamb gyros wrap"), "a wrap is bread and salad too")
        XCTAssertNotEqual(FoodReference.match("Lamb leg")?.name, "Lamb gyros meat")
        XCTAssertEqual(FoodTable.au.best("Lamb souvlaki", tags: [])?.name, "Lamb, kebab, marinated, cooked, added fat")
    }

    /// Other countries' tables, after the country's own and the US dishes; a fallback can't add a word that makes it
    /// another food (liver, flour, raw, potato, soup), as tools/ai-test/tables.js.
    func testWorldTableFindsDishesButNotOtherFoods() {
        XCTAssertEqual(FoodTable.world.best("Chicken tikka masala", tags: [])?.name, "Tikka masala w/ chicken")
        XCTAssertEqual(FoodTable.world.best("Doner kebab", tags: [])?.name, "Doner kebab, flatbread filled with grilled poultry, salad and sauce")
        XCTAssertNil(FoodTable.world.best("Pork dumplings, steamed", tags: []))   // not Palatine pork liver dumplings, nor potato ones
        XCTAssertNil(FoodTable.world.best("Spätzle, cheese", tags: []))           // not spätzle flour
        XCTAssertNotEqual(FoodTable.world.best("Goulash, beef", tags: [])?.name, "Goulash soup")
    }

    /// The weighed plates (Nutrition5k, Nov 2026): a food is held to what it is, not what it's in, on, with or for.
    func testAFoodsKindIsWhatItIsNotWhatItsWith() {
        XCTAssertNil(Sanity.range("Butter, melted in the eggs"), "butter isn't eggs")
        XCTAssertNil(Sanity.range("Steak, sliced, grilled with herbs"), "steak isn't a herb")
        XCTAssertNotEqual(Sanity.range("Mayonnaise, in the tuna salad")?.label, "raw fish")
        XCTAssertNil(Sanity.range("Oil, for frying the rice"))
        XCTAssertEqual(Sanity.range("Tuna, canned, flaked")?.label, "cooked fish", "canned is cooked")
        XCTAssertNotEqual(Sanity.range("Semi-dried tomato")?.label, "leafy or non-starchy veg")
        XCTAssertEqual(Sanity.range("Scrambled eggs")?.label, "eggs")
        XCTAssertEqual(Sanity.range("Beef, rare")?.label, "rare lean beef", "rare is read from the whole name")
    }

    /// ...and matched to the food itself, never a version or a part nobody asked for.
    func testNoUnaskedVersionOrOtherFood() {
        let t = FoodTable.au
        let grilled = t.best("Chicken pieces, grilled", tags: ["grilled", "skin off"])?.name.lowercased() ?? ""
        XCTAssertTrue(grilled.contains("chicken") && !grilled.contains("coated") && !grilled.contains("fast food"), grilled)
        let rice = t.best("Rice, white, cooked", tags: ["cooked", "boiled", "plain"])?.name.lowercased() ?? ""
        XCTAssertTrue(rice.contains("white") && !rice.contains("brown"), rice)
        XCTAssertFalse((t.best("Chicken, shredded, cooked", tags: ["cooked", "skin off"])?.name ?? "").lowercased().contains("feet"))
        XCTAssertFalse((t.best("Braised meat with grain and tomato", tags: ["cooked"])?.name ?? "").lowercased().contains("tomato"))
        XCTAssertFalse((t.best("Quinoa patty, pan fried", tags: ["cooked", "fried"])?.name ?? "").lowercased().contains("fish"))
    }

    /// A weight they give is how much, not their numbers: the calories stay the AI's to be checked (the owner's hotpot,
    /// 15 Nov: "125g beef hotpot rolls" came out as their own 334 kcal and was never checked).
    func testAWeightAloneIsntTheirNumbers() {
        func from(_ said: String) -> String { str(list(Assistant.tidied(["parts": [["name": "Beef hotpot rolls", "grams": 125, "numbers_from": "them"]]], said: said, photos: false)["parts"])[0]["numbers_from"]) }
        XCTAssertEqual(from("Had half this packet, 135g cabbage, 125g beef hotpot rolls and didn't drink any of the soup"), "estimate")
        XCTAssertEqual(from("125 g beef rolls, 334 kcal"), "them")
        XCTAssertEqual(from("beef rolls 125g, 20g protein"), "them")
        XCTAssertEqual(from("Beef rolls 300 cal 20p 0c 25f"), "them")
        XCTAssertEqual(from("918 g chicken breast raw, now 553 g cooked"), "them", "a batch weighed raw and cooked is worked out from its totals")
    }

    /// Black beans aren't black bean sauce (the owner's burrito, 15 Nov).
    func testAFoodIsntASauceMadeWithIt() {
        XCTAssertFalse((FoodTable.au.best("Black beans", tags: ["cooked"])?.name ?? "").lowercased().contains("sauce"))
        XCTAssertFalse((FoodTable.au.best("Black beans", tags: [])?.name ?? "").lowercased().contains("sauce"))
    }

    /// A tinga, 21 Nov: "Onion, cooked in chicken water" found the fried spring onion, and any cooked tomato sundried
    /// tomato (a sanity check threw that out; it shouldn't have come up). Cooked in water is boiled; a spring onion,
    /// sundried tomato or tomato paste is another food unless it's said; simmered isn't the added-fat version; and
    /// fresh isn't canned.
    func testCookedInWaterAndVarietiesOnlyWhenSaid() {
        XCTAssertEqual(best("Onion, cooked in chicken water", []), "Onion, mature, peeled, boiled, microwaved or steamed, drained")
        XCTAssertEqual(best("Tomato, fresh, simmered", []), "Tomato, common, raw")
        XCTAssertEqual(best("Spring onion", []), "Onion, spring, fresh, raw")
        XCTAssertEqual(best("Sundried tomato", []), "Tomato, sundried")
        XCTAssertFalse((best("Tomato, boiled", []) ?? "").lowercased().contains("sundried"))
        XCTAssertFalse((best("Tomato, boiled", []) ?? "").lowercased().contains("added fat"))
    }

    /// The same tinga, later (21 Nov): "Tomato, simmered" tagged cooked went past the raw tomato to a relative,
    /// "Tomato, cooked, added fat" (and sundried would have fitted the tag as well). Tagged, the rules still hold.
    func testTaggedCookedKeepsTheSameRules() {
        let t = (best("Tomato, simmered", ["cooked"]) ?? "").lowercased()
        for no in ["added fat", "sundried", "puree", "paste", "canned", "stuffed"] { XCTAssertFalse(t.contains(no), "\(t) for a simmered tomato") }
        XCTAssertTrue((best("Red onion, cooked in the tinga", ["cooked"]) ?? "").lowercased().contains("red"))
        XCTAssertTrue((best("Tomato, fried in olive oil", ["cooked"]) ?? "").lowercased().contains("tomato"))
    }

    /// Rice vinegar isn't cooked rice (it was called off at 20 kcal a 100 g, 21 Nov).
    func testRiceVinegarIsntRice() {
        XCTAssertNotEqual(Sanity.range("Rice vinegar")?.label, "cooked rice or pasta")
        XCTAssertNotEqual(Sanity.range("Rice paper rolls")?.label, "cooked rice or pasta")
        XCTAssertEqual(Sanity.range("Rice, white, cooked")?.label, "cooked rice or pasta")
    }

    /// Doujiang is soy milk, not toddler soy formula; a youtiao isn't a glazed doughnut (21 Nov, a Shanghai breakfast).
    func testSoyMilkAndFriedDough() {
        XCTAssertEqual(FoodTable.au.find("Soy milk, doujiang")?.name, "Soy beverage, regular fat (~3%), unfortified")
        XCTAssertFalse(FoodReference.sameFood(asked: "Soy milk, doujiang", got: "Toddler milk, soy, made with water"))
        XCTAssertFalse(FoodReference.sameFood(asked: "Youtiao, fried dough stick", got: "Doughnuts, yeast-leavened, glazed, enriched (includes honey buns)"))
        XCTAssertTrue(FoodReference.sameFood(asked: "Glazed doughnut", got: "Doughnuts, yeast-leavened, glazed, enriched (includes honey buns)"))
    }

    /// A Melbourne bakery's plate, 6 Dec: "Croissant, almond" was counted as "Croissant, chocolate filled", "Cookie,
    /// banana chocolate" as "Cookie dough, raw" and "Bread, sesame swirl dough" as "Bread, white, commercially prepared,
    /// toasted". The flavour they named is the food, and a dough or a toast nobody said isn't.
    func testABakerysPlateKeepsItsFlavoursAndForms() {
        XCTAssertEqual(best("Croissant, almond", ["bought", "filled"]), "Croissant, almond")
        XCTAssertEqual(best("Croissant, almond", []), "Croissant, almond")
        XCTAssertEqual(best("Croissant, plain", ["bought", "baked", "filled"]), "Croissant, plain")
        for tags in [["bought", "baked", "filled"], []] {
            let cookie = (best("Cookie, banana chocolate", tags) ?? "").lowercased()
            XCTAssertFalse(cookie.contains("dough") || cookie.contains("raw"), "\(cookie) for a baked cookie")
        }
        let bread = (best("Bread, sesame swirl dough", ["bought", "baked", "filled"]) ?? "").lowercased()
        XCTAssertFalse(bread.contains("toasted") || bread.contains("garlic"), "\(bread) for a sesame swirl")
        // the server's US entries get the same check
        XCTAssertTrue(FoodReference.differentDish("Bread, sesame swirl dough", "Bread, white, commercially prepared, toasted"))
        XCTAssertTrue(FoodReference.differentDish("Croissant, almond", "Croissant, chocolate filled"))
        XCTAssertTrue(FoodReference.differentDish("Cookie, banana chocolate", "Cookie dough, raw"))
        XCTAssertFalse(FoodReference.differentDish("Croissant, plain", "Croissant, plain"))
    }

    /// 1.5.22, the same plate: the croissant's flaked almonds took almond oil's numbers (133 kcal for 15 g, no protein);
    /// and "Almond milk" had gone to milk chocolate with almonds. A thing made from the food isn't it.
    func testAlmondsArentTheirOilAndAlmondMilkIsntChocolate() {
        XCTAssertEqual(best("Almonds, flaked, baked", ["bought", "baked"]), "Nut, almond, with skin, roasted, unsalted")
        XCTAssertEqual(best("Almonds, flaked, toasted", ["baked"]), "Nut, almond, with skin, roasted, unsalted")
        XCTAssertTrue(FoodTable.changesFood("Oil, almond", said: "Almonds, flaked, baked"))
        XCTAssertTrue(FoodTable.changesFood("Juice, orange, commercial", said: "Orange"))
        XCTAssertFalse(FoodTable.changesFood("Flour, cornflour, from maize starch", said: "Cornflour"))
        XCTAssertFalse(FoodTable.changesFood("Juice, lime", said: "Lime juice"))
        XCTAssertEqual(best("Almond milk", []), "Almond beverage, not further defined")
        XCTAssertEqual(best("Oat milk, barista", []), "Oat beverage, not further defined")
    }

    /// 7 Dec, a sweep after the almond oil: a food isn't its drink, butter, meal, mix, or its dried or preserved form, and
    /// our own pairings (bagels, crumpets, digestives) aren't turned down by the checks for the matcher's guesses.
    func testAFoodIsntItsDrinkButterMealMixOrDriedForm() {
        XCTAssertEqual(best("Peanuts", ["bought"]), "Nut, peanut, with skin, raw, unsalted")
        XCTAssertEqual(best("Walnuts", ["raw"]), "Nut, walnut, raw, unsalted")
        XCTAssertEqual(best("Almonds, raw", ["raw"]), "Nut, almond, with skin, raw, unsalted")
        XCTAssertEqual(best("Rice", ["cooked", "boiled"]), "Rice, white, boiled or rice cooker, no added salt")
        XCTAssertTrue(FoodTable.changesFood("Peanut butter, smooth & crunchy, added sugar & salt", said: "Peanuts"))
        XCTAssertFalse(FoodTable.changesFood("Peanut butter, smooth & crunchy, added sugar & salt", said: "Peanut butter"))
        XCTAssertTrue(FoodTable.changesFood("Oat beverage, fluid, unfortified", said: "Oats"))
        XCTAssertFalse(FoodTable.changesFood("Oat beverage, not further defined", said: "Oat milk"))
        XCTAssertTrue(FoodTable.changesFood("Nut, almond meal", said: "Almonds"))
        XCTAssertTrue(FoodTable.changesFood("Mixed nuts, almond, cashew & walnut, unsalted", said: "Walnuts"))
        XCTAssertTrue(FoodTable.changesFood("Lemon, preserved", said: "Lemon"))
        XCTAssertTrue(FoodTable.changesFood("Ginger, dried, ground", said: "Ginger", tags: ["cooked"]))
        XCTAssertFalse(FoodTable.changesFood("Seed, chia, dried", said: "Chia seeds"))
        XCTAssertFalse(FoodTable.changesFood("Bean, soya (soy), dried, boiled, drained", said: "Soy beans"))
        XCTAssertTrue(FoodReference.differentDish("Pecans", "Pecans, honey roasted"))
        XCTAssertTrue(Assistant.sameFood("Toast, white", "Bread, from white flour, toasted"))
        XCTAssertTrue(Assistant.sameFood("Milk, full cream", "Milk, cow, fluid, regular fat (~3.5%)"))
        XCTAssertTrue(Assistant.sameFood("Flaked almonds", "Nut, almond, with skin, roasted, unsalted"))
        for (said, entry) in [("Crumpet", "Crumpet, from white flour, toasted"), ("Bagel, sesame", "Bagel, from white flour, commercial"),
                              ("Biscuit base, digestive", "Biscuit, sweet, wheatmeal"), ("Custard creams", "Biscuit, sweet, cream filled, commercial")] {
            XCTAssertEqual(best(said, ["bought"]), entry, said)
            if let f = FoodTable.au.best(said, tags: ["bought"]) { XCTAssertTrue(FoodTable.au.listed(said, as: f), said) }
        }
    }

    /// Live runs, 6 Dec: the AI names a baked bake's base "Cookie dough, chocolate chip" or "Brioche swirl dough,
    /// laminated", tagged bought, baked, filled. Baked or cooked, it's never a raw dough.
    func testABakedPartIsntRawDough() {
        for name in ["Cookie dough, chocolate chip", "Cookie dough, banana chocolate, dense", "Brioche swirl dough, laminated"] {
            let got = (best(name, ["bought", "baked", "filled"]) ?? "").lowercased()
            XCTAssertFalse(got.contains("raw"), "\(got) for \(name)")
        }
        XCTAssertTrue(FoodTable.changesFood("Cookie dough, raw", said: "Cookie dough, chocolate chip", tags: ["bought", "baked", "filled"]))
        // cooked from a raw weight is still cooked
        XCTAssertTrue(FoodTable.changesFood("Chicken, breast, lean flesh, raw", said: "Chicken breast, cooked, from 147 g raw"))
        XCTAssertFalse((best("Chicken breast, cooked, from 147 g raw", []) ?? "").lowercased().contains("raw"))
        // and said raw, it isn't a cooked one
        XCTAssertFalse((best("Bacon, streaky, raw", ["raw"]) ?? "").lowercased().contains("cooked"))
    }

    /// The same run's other parts: a bakery's flavours and fillings, a kebab's meat, a fried schnitzel and fried chips.
    func testBakeryFlavoursAndTakeawayParts() {
        XCTAssertEqual(best("Muffin, banana", ["bought", "baked"]), "Muffin, cake-style, banana")
        XCTAssertEqual(best("Scone, date", ["bought", "baked"]), "Scone, fruit, commercial")
        XCTAssertEqual(best("Tart, lemon", ["bought"]), "Tart, citrus")
        XCTAssertEqual(best("Croissant, ham and cheese", ["bought", "baked", "filled"]), "Croissant, with ham & cheese")
        XCTAssertFalse((best("Pie, beef", ["bought", "baked"]) ?? "").lowercased().contains("apple"))
        XCTAssertFalse((best("Danish, apricot", ["bought", "baked"]) ?? "").lowercased().contains("salami"))
        XCTAssertTrue(FoodReference.differentDish("Danish, apricot", "Salami, danish"))
        XCTAssertEqual(best("Lamb, kebab meat, grilled", ["bought", "grilled"]), "Lamb, kebab, marinated, cooked, added fat")
        XCTAssertEqual(best("Chicken schnitzel, crumbed, fried", ["bought", "fried"]), "Chicken, schnitzel, breadcrumb coating, deep fried")
        // fried chips are the takeaway shop's, about 240 kcal a 100 g, not a boiled potato
        let chips = FoodTable.au.best("Chips, fried", tags: ["bought", "fried"])
        XCTAssertEqual(chips?.name, "Potato, chips, regular, independent takeaway outlet, deep fried, blended oil, salted")
        XCTAssertGreaterThan(chips?.kcal ?? 0, 200)
        // untagged, a roast potato's "salted" doesn't make it salted crisps
        XCTAssertFalse((best("Potato, salted, roasted", []) ?? "").lowercased().contains("crisps"))
    }

    /// What the flavour rule mustn't catch: a food named for one (kaya), a flavours entry that only rules others out
    /// (pistachio gelato), a glazed doughnut as an iced one, a seasoning mix, "chocolate or unflavoured" whey.
    func testFlavourRuleLeavesTheRestAlone() {
        XCTAssertFalse(FoodReference.differentDish("Pandan kaya custard", "Kaya"))
        XCTAssertEqual(best("Gelato, pistachio", ["bought"]), "Gelato or sorbet, milk based, non-chocolate or coffee flavours")
        XCTAssertFalse(FoodTable.changesFood("Doughnut, iced", said: "Doughnut, glazed"))
        XCTAssertFalse(FoodTable.changesFood("Taco seasoning mix, chilli-based", said: "Taco seasoning mix"))
        XCTAssertFalse(FoodTable.changesFood("Protein powder, whey based, >70% protein, added vitamins & minerals",
                                             said: "Whey protein powder, chocolate or unflavoured"))
        XCTAssertEqual(best("Rump steak", ["grilled"]), "Beef, rump steak, lean, grilled, no added fat")
    }
}
