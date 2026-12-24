import XCTest
@testable import CheatDays

/// The checks before numbers are logged, from real slips found while logging.
final class SanityTests: XCTestCase {
    func testABarcodeEntryThatDoesntAddUpIsWarnedAbout() {
        func food(_ name: String, _ k: Double, _ p: Double, _ c: Double, _ f: Double) -> JSON { ["name": name, "kcalPer100": k, "p100": p, "c100": c, "f100": f, "unit": "g"] }
        // real Open Food Facts entries: the Koala's label says 502 kcal
        let koala = Sanity.barcodeWarning(food("Caramello Koala", 315, 21, 9, 3))
        XCTAssertEqual(koala, "It says 315 kcal per 100 g, but its protein, carbs and fat only make about 147. Barcode entries are added by volunteers, so this one may be wrong.")
        XCTAssertNil(Sanity.barcodeWarning(food("Low GI Protein Wraps", 246, 10.3, 41.4, 2.6)), "numbers that fit")
        XCTAssertNotNil(Sanity.barcodeWarning(food("Too much", 400, 60, 40, 10)), "more than its own weight")
        XCTAssertNotNil(Sanity.barcodeWarning(food("Plain biscuit", 200, 6, 60, 20)), "calories too low for its macros")
        XCTAssertNil(Sanity.barcodeWarning(food("Red wine", 80, 0.2, 0.2, 0)), "alcohol's energy isn't in the macros")
        XCTAssertNil(Sanity.barcodeWarning(food("Sugar free lollies", 200, 0, 90, 0)), "sugar alcohols give less energy")
        XCTAssertNil(Sanity.barcodeWarning(["name": "No macros", "kcalPer100": 300]), "nothing to compare it with")
    }

    func testCaloriesThatDontFitTheMacrosAreFixed() {
        // a cabbage salad card said 2 kcal with 5 g carbs
        let r = Sanity.check(name: "Cabbage salad", grams: 100, kcal: 2, p: 1, c: 5, f: 0)
        XCTAssertEqual(r.kcal, 24)
        XCTAssertFalse(r.flags.isEmpty)
        // and a sensible one passes untouched
        let ok = Sanity.check(name: "Cabbage", grams: 100, kcal: 25, p: 1.3, c: 5.8, f: 0.1)
        XCTAssertEqual(ok.kcal, 25)
        XCTAssertTrue(ok.flags.isEmpty)
    }

    func testProteinBeyondWhatTheFoodHasIsFlagged() {
        // "Aldi BBQ shredded chicken, 140 g" logged at 49 g protein: 35 g per 100 g
        let r = Sanity.check(name: "Aldi BBQ shredded chicken", grams: 140, kcal: 322, p: 49, c: 2, f: 20)
        XCTAssertTrue(r.flags.contains { $0.contains("protein per 100 g") })
        XCTAssertTrue(Sanity.check(name: "Aldi BBQ shredded chicken", grams: 140, kcal: 322, p: 35, c: 2, f: 20).flags.allSatisfy { !$0.contains("protein per 100 g") })
    }

    /// "Chicken breast, cooked, from 189 g raw" at 142 g: held to raw chicken's range at its cooked weight, the right
    /// numbers were called wrong and swapped for raw chicken's (17 Nov). Its numbers are the raw lot's, checked at 189 g.
    func testCookedFromARawWeightIsCheckedAtThatWeight() {
        let name = "Chicken breast, cooked, from 189 g raw"
        XCTAssertEqual(Sanity.rawWeight(name), 189)
        XCTAssertEqual(Sanity.rawName(name), "Chicken breast, raw")
        XCTAssertEqual(Sanity.rawName("Boiled chicken thigh (from 220 g raw)"), "chicken thigh, raw")
        XCTAssertNil(Sanity.rawWeight("Chicken breast, 100 g of it, from 189 g raw"), "a share of the lot isn't the lot")
        XCTAssertNil(Sanity.rawWeight("Chicken breast, raw"))
        XCTAssertTrue(Sanity.check(name: name, grams: 142, kcal: 185, p: 42.5, c: 0, f: 2).flags.isEmpty, "189 g raw breast's own numbers")
        XCTAssertFalse(Sanity.check(name: name, grams: 142, kcal: 139, p: 31, c: 0, f: 1).flags.isEmpty, "raw numbers on the cooked weight are too low")
    }

    func testANearZeroDatabaseValueDoesntReplaceRealFood() {
        // the AI said 100 kcal for 400 g of cabbage; a per-gram value (2) read as per 100 g mustn't win
        XCTAssertFalse(Sanity.prefersDatabase(2, aiKcal: 100, grams: 400, name: "Cabbage"))
        XCTAssertTrue(Sanity.prefersDatabase(25, aiKcal: 100, grams: 400, name: "Cabbage"))
        // the AI's own near-zero still loses to a sensible value
        XCTAssertTrue(Sanity.prefersDatabase(25, aiKcal: 2, grams: 105, name: "Cabbage"))
    }

    func testFarApartTheOneThatFitsTheFoodWins() {
        // cooked rice: the AI said 650 per 100 g (dry rice), the database 130 (cooked)
        XCTAssertTrue(Sanity.prefersDatabase(130, aiKcal: 975, grams: 150, name: "Cooked rice"))
        // and a database row at 650 for cooked rice loses to the AI's 130
        XCTAssertFalse(Sanity.prefersDatabase(650, aiKcal: 195, grams: 150, name: "Cooked rice"))
    }

    func testSwapsAreLikeForLike() {
        XCTAssertTrue(FoodKind.swaps("Beef chuck steak", "Jindurra Station Beef Chuck"))
        XCTAssertTrue(FoodKind.swaps("Chicken thigh", "Beef mince"))          // protein for protein
        XCTAssertFalse(FoodKind.swaps("Beef chuck steak", "Kewpie mayo"))
        XCTAssertFalse(FoodKind.swaps("Beef chuck steak", "S&B curry sauce mix"))
        XCTAssertFalse(FoodKind.swaps("Beef chuck steak", "Greek yoghurt bowl"))
        XCTAssertTrue(FoodKind.swaps("Jasmine rice, cooked", "SunRice sushi rice"))
        XCTAssertEqual(FoodKind.of("Berg pepperoni"), .meat)
    }

    @MainActor func testADishsCaloriesPer100gRange() {
        XCTAssertEqual(CookedWeightCard.dishRange("Hearty Beef and Carrot Curry").hi, 200)
        XCTAssertEqual(CookedWeightCard.dishRange("Protein brownies").hi, 450)
    }

    @MainActor func testABodyFatGoalsWeight() {
        // 80 kg at 14.5% body fat, aiming for 13%: about 78 kg once a little lean loss is counted
        let g = Store.fatGoal(weight: 80, fatPct: 14.5, target: 13)
        XCTAssertEqual(g.weight, 78.2, accuracy: 0.15)
        XCTAssertEqual(g.fat / g.weight, 0.13, accuracy: 0.001)
        // and back: the goal weight that came to says the same body fat (one goal, two ways, 18 Nov)
        XCTAssertEqual(Store.fatAt(weight: 80, fatPct: 14.5, goal: g.weight), 13, accuracy: 0.1)
        XCTAssertEqual(Store.fatAt(weight: 80, fatPct: 14.5, goal: 80), 14.5, accuracy: 0.001, "the goal where you are is where you are")
        XCTAssertLessThan(Store.fatAt(weight: 80, fatPct: 14.5, goal: 75), 14.5, "a lower goal weight is leaner")
    }

    func testRangesByKind() {
        XCTAssertEqual(Sanity.range("Muscle Nation protein powder")?.label, "protein powder")
        XCTAssertEqual(Sanity.range("Beef chuck, raw")?.label, "raw beef chuck")
        XCTAssertNil(Sanity.range("Berg pepperoni"))   // not a pepper
        XCTAssertNil(Sanity.range("Water"))
        XCTAssertEqual(Sanity.range("Full-egg mayonnaise")?.label, "mayonnaise", "mayo, not eggs")
        XCTAssertEqual(Sanity.range("Eggs")?.label, "eggs")
        XCTAssertEqual(Sanity.range("White sandwich bread")?.label, "bread")
        XCTAssertNil(Sanity.range("Eggplant"), "not an egg")
        // 24 Dec: a Kinder Surprise at 545 kcal a 100 g was "off for eggs (usually 125–210)"
        for sweet in ["Kinder Surprise egg", "Cadbury Creme Egg", "Easter egg, milk chocolate", "Mini eggs"] {
            let r = Sanity.range(sweet)
            XCTAssertEqual(r?.label, "a chocolate egg", sweet)
            XCTAssertTrue((r?.lo ?? 0) < 440 && (r?.hi ?? 0) > 545, sweet)
        }
        for hens in ["Egg, fried", "Eggs, scrambled with cheese", "Boiled eggs"] { XCTAssertEqual(Sanity.range(hens)?.label, "eggs", hens) }
        XCTAssertNil(Sanity.range("Rolled oats"), "not a roll")
        XCTAssertNil(Sanity.range("Bunch of coriander"), "not a bun")
    }

    func testProteinNoMoreThanTheFoodHas() {
        // the planner's egg sandwich: 2 large eggs (100 g) written down with 30 g protein
        XCTAssertEqual(Sanity.protein(name: "Eggs", grams: 100, p: 30), 14)
        XCTAssertEqual(Sanity.protein(name: "Eggs", grams: 100, p: 12.6), 12.6, "a real figure is kept")
        XCTAssertEqual(Sanity.protein(name: "White bread", grams: 80, p: 20), 10.4)
        XCTAssertEqual(Sanity.protein(name: "Mystery dish", grams: 300, p: 60), 60, "nothing to go on: unchanged")
    }

    /// A dressing that is oil has oil's calories; one that isn't still can't.
    func testAnOilDressingCanBeAllOil() {
        XCTAssertTrue(Sanity.check(name: "Olive oil dressing", grams: 8, kcal: 71, p: 0, c: 0, f: 8).flags.isEmpty)
        XCTAssertFalse(Sanity.check(name: "Caesar dressing", grams: 10, kcal: 89, p: 0, c: 0, f: 10).flags.isEmpty)
    }

    /// Hotpot's beef and lamb rolls are rolled slices of meat, not bread rolls.
    func testHotpotRollsAreNotBread() {
        XCTAssertNotEqual(Sanity.range("Beef and lamb hotpot rolls, boiled")?.label, "bread")
        XCTAssertNotEqual(Sanity.range("Lamb rolls")?.label, "bread")
        XCTAssertEqual(Sanity.range("Bread rolls, white")?.label, "bread")
    }

    /// A dish named after its vegetable isn't held to a vegetable's numbers (nor a chicken stir fry to plain chicken's).
    func testADishWithAVegInItsNameIsntThatVeg() {
        XCTAssertNotEqual(Sanity.range("Spinach and ricotta cannelloni")?.label, "leafy or non-starchy veg")
        XCTAssertNotEqual(Sanity.range("Chicken and broccoli stir fry")?.label, "leafy or non-starchy veg")
        XCTAssertNotEqual(Sanity.range("Chicken and broccoli stir fry")?.label, "cooked chicken")
        XCTAssertNotEqual(Sanity.range("Mushroom risotto")?.label, "leafy or non-starchy veg")
        XCTAssertEqual(Sanity.range("Broccoli, steamed")?.label, "leafy or non-starchy veg", "a vegetable on its own still is")
        XCTAssertEqual(Sanity.range("Chicken breast, grilled")?.label, "cooked chicken")
    }

    /// A label's calories aren't raised from its macros: fibre and polyols count for less than 4 kcal a gram.
    func testALabelsCaloriesStand() {
        let bar: JSON = ["name": "Protein bar", "grams": 60, "kcal": 190, "protein_g": 21, "carbs_g": 22, "fat_g": 8, "src": "label", "numbers_from": "label"]
        XCTAssertEqual(num(list(Assistant.sane(["parts": [bar]] as JSON)["parts"])[0]["kcal"]), 190)
    }
}
