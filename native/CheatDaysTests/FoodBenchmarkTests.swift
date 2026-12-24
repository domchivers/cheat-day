import XCTest
@testable import CheatDays

/// What the app's AI really wrote for recipes on 31 October, through the checks: each must land near the reference.
@MainActor
final class FoodBenchmarkTests: XCTestCase {
    private func ing(_ name: String, _ grams: Double, _ kcal: Double, _ p: Double = 0, _ c: Double = 0, _ f: Double = 0) -> JSON {
        ["name": name, "amount": "\(Int(grams)) g", "grams": grams, "kcal": kcal, "protein_g": p, "carbs_g": c, "fat_g": f]
    }
    private func out(_ i: JSON) -> JSON { FoodReference.checked([i]).items[0] }

    func testKingfishAndChuckComeOutRight() {
        let fish = out(ing("Kingfish fillet, skinless and boneless", 250, 257, 45, 0, 8))
        XCTAssertEqual(num(fish["kcal"]) ?? 0, 512, accuracy: 10)
        XCTAssertEqual(num(fish["protein_g"]) ?? 0, 57, accuracy: 2)
        XCTAssertEqual(num(out(ing("Beef chuck steak", 818, 2045, 172, 0, 147))["kcal"]) ?? 0, 1472, accuracy: 10)
    }

    func testTheTableMatchesAustralianData() {
        for (name, kcal) in [("Lamb mince", 144.0), ("Pork belly", 307), ("Chicken mince", 97), ("Sirloin steak", 143), ("Scotch fillet", 179), ("Beef mince", 183), ("Chicken breast", 98)] {
            XCTAssertEqual(FoodReference.match(name)?.kcal, kcal, name)
        }
        XCTAssertEqual(FoodReference.match("Cocoa powder")?.kcal, 327, "the owner's own label stays")
        XCTAssertTrue(FoodReference.checked([ing("Chicken breast", 100, 98, 22.5, 0, 0.8)]).flags.isEmpty, "the table's own number isn't flagged")
    }

    func testChickenThighFilletsAreRaw() {
        XCTAssertEqual(num(out(ing("Chicken Thigh Fillets", 300, 630, 54, 0, 45))["kcal"]) ?? 0, 312, accuracy: 5)
        XCTAssertEqual(num(out(ing("Chicken thigh, skin on", 300, 630, 54, 0, 45))["kcal"]) ?? 0, 630, accuracy: 40)
    }

    func testFryingOilCountsWhatsAbsorbed() {
        let oil = out(ing("Vegetable Oil for frying", 400, 3536, 0, 0, 400))
        XCTAssertEqual(num(oil["kcal"]) ?? 0, 442, accuracy: 5)
        XCTAssertEqual(num(oil["grams"]), 50)
        XCTAssertEqual(num(out(ing("Olive oil", 30, 265, 0, 0, 30))["kcal"]), 265, "a normal spoon of oil is left alone")
    }

    func testCocoa() { XCTAssertEqual(num(out(ing("Cocoa powder", 40, 92, 7.8, 9.2, 5.4))["kcal"]) ?? 0, 131, accuracy: 2) }

    func testOnlyThePlainRawFoodMatches() {
        for name in ["Chicken stock", "Smoked salmon", "Fish sauce", "Canned tuna", "Grilled chicken breast", "Peanut butter", "Chicken salad", "Beef burger",
                     // cooked, so not the raw entry's numbers on a cooked weight
                     "Prawns, boiled", "Chicken thigh, boiled", "Seared scotch fillet", "Beef chuck, slow cooked", "Lamb shoulder, stewed"] {
            XCTAssertNil(FoodReference.match(name), name)
        }
        XCTAssertEqual(FoodReference.match("Sashimi grade Atlantic salmon, cubed")?.name, "Salmon")
        XCTAssertEqual(FoodReference.match("Lean beef mince")?.name, "Beef mince, lean")
        XCTAssertEqual(FoodReference.match("Beef mince")?.name, "Beef mince")
    }

    func testAGoodNumberIsLeftAlone() {
        let (x, changed) = FoodReference.corrected(ing("Salmon fillet", 150, 312, 30, 0, 20))
        XCTAssertFalse(changed)
        XCTAssertEqual(num(x["kcal"]), 312)
    }

    func testADatabaseRowMustBeTheSameFood() {
        XCTAssertFalse(FoodReference.sameFood(asked: "Crustaceans, shrimp, mixed species, raw", got: "Crustaceans, shrimp, mixed species, canned"))
        XCTAssertFalse(FoodReference.sameFood(asked: "Oats", got: "Oats, puffed"))
        XCTAssertFalse(FoodReference.sameFood(asked: "Peanut butter, smooth", got: "Peanut butter, smooth, reduced fat"))
        XCTAssertTrue(FoodReference.sameFood(asked: "Rice, cooked", got: "Rice, white, cooked"))
    }

    func testAlcoholIsntFlagged() {
        // named by the grape, not the word wine (24 Dec): half a 750 ml bottle over two glasses
        for wine in ["Lindeman's Bin 65 Chardonnay", "Penfolds Shiraz", "Oyster Bay Sauvignon Blanc", "Pinot noir", "Whispering Angel Rosé"] {
            XCTAssertTrue(Sanity.check(name: wine, grams: 187, kcal: 140, p: 0.2, c: 2, f: 0).flags.isEmpty, wine)
        }
        // food with too many calories for its macros is still pointed out, cooked with wine or beer or not
        for food in ["Beef and shiraz pie", "Beer battered fish"] {
            XCTAssertFalse(Sanity.check(name: food, grams: 187, kcal: 640, p: 18, c: 30, f: 15).flags.isEmpty, food)
        }
        XCTAssertFalse(Sanity.check(name: "Margarita pizza", grams: 187, kcal: 440, p: 10, c: 20, f: 5).flags.isEmpty)
        XCTAssertTrue(Sanity.check(name: "Dry red wine", grams: 250, kcal: 210, p: 0, c: 7, f: 0).flags.isEmpty)
        // (5 Dec) champagne was flagged "a lot more than its protein, carbs and fat make"
        XCTAssertTrue(Sanity.check(name: "Champagne", grams: 300, kcal: 180, p: 0, c: 3, f: 0).flags.isEmpty)
        XCTAssertTrue(Sanity.check(name: "Prosecco, 1 flute", grams: 150, kcal: 100, p: 0, c: 2, f: 0).flags.isEmpty)
        XCTAssertTrue(Sanity.check(name: "Aperol spritz", grams: 250, kcal: 160, p: 0, c: 12, f: 0).flags.isEmpty)
        XCTAssertFalse(Sanity.check(name: "Chocolate cake, uniced", grams: 115, kcal: 700, p: 9, c: 50, f: 23).flags.isEmpty, "food still checked")
    }

    func testTooManyPhotosSaysSo() {
        XCTAssertTrue(Gemini.failed(photos: 8, status: 400).contains("up to 4"))
        XCTAssertTrue(Gemini.failed(photos: 8, status: 413).contains("up to 4"))
        for (n, s) in [(8, 502), (4, 400), (0, 400)] { XCTAssertEqual(Gemini.failed(photos: n, status: s), "That didn't go through. Try again.") }
        XCTAssertEqual(Gemini.failed(photos: 8, status: nil), "That didn't go through. Try again.")
    }

    func testAskingToFindSomethingMaySearch() {
        XCTAssertTrue(Assistant.wantsLookup("Find the official source then?"))
        XCTAssertTrue(Assistant.wantsLookup("can you look it up"))
        XCTAssertFalse(Assistant.wantsLookup("2 eggs on toast"))
        XCTAssertFalse(Assistant.wantsLookup("How's this?"))
    }

    func testAnOldMealWithoutMacrosStillHasProtein() {
        let items: [JSON] = [["name": "Flour, plain", "kcal": 255, "grams": 70, "kcalPer100": 364], ["name": "Whey protein powder", "kcal": 95, "grams": 25, "kcalPer100": 380],
                             ["name": "Cocoa powder", "kcal": 46, "grams": 20, "kcalPer100": 228], ["name": "Egg, raw", "kcal": 72, "grams": 50, "kcalPer100": 143]]
        let b = Store.shared.mealBasis(["name": "Protein brownie", "portions": 1, "items": items])
        XCTAssertGreaterThan(num(b["pServ"]) ?? 0, 25)
        XCTAssertNil(Store.withMacros(["name": "Flour, plain", "kcal": 10, "grams": 70, "kcalPer100": 14])["p100"])   // not really flour by its calories
    }

    // round two: what the AI wrote for new dishes
    func testCookedNumbersOnRawChickenAreFixed() {
        XCTAssertEqual(num(out(ing("Chicken breast, skinless", 300, 495, 93, 0, 11))["kcal"]) ?? 0, 294, accuracy: 5)
    }

    func testProteinOffIsFixedToo() {
        let steak = out(ing("Scotch Fillet Steak", 250, 650, 35, 0, 55))
        XCTAssertEqual(num(steak["protein_g"]) ?? 0, 56, accuracy: 1)
    }

    func testBonesAndWholeFishDontCount() {
        XCTAssertEqual(num(out(ing("Whole fresh Australian snapper", 700, 770, 133, 0, 20))["kcal"]) ?? 0, 306, accuracy: 5)
        XCTAssertEqual(num(out(ing("Chicken drumsticks", 500, 860, 85, 0, 55))["kcal"]) ?? 0, 554, accuracy: 5)
        XCTAssertEqual(num(out(ing("Boneless kingfish fillet", 100, 146, 23, 0, 5))["kcal"]), 205)
    }

    func testAProteinDishWithoutProteinIsFlagged() {
        let items = [ing("Butter", 115, 828), ing("Sugar", 200, 800), ing("Eggs", 100, 143, 13, 1, 10)]
        XCTAssertNotNil(FoodReference.protein(promisedBy: "Protein brownie", in: items))
        XCTAssertNil(FoodReference.protein(promisedBy: "Brownie", in: items))
    }
}
