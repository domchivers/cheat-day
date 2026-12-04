import XCTest
@testable import CheatDays

/// 4 Dec, the owner's miso chicken udon: 234 g raw chicken breast came back at 229 kcal and 53 g protein (both right for
/// the food table) with 53 g carbs, the protein copied into carbs. The check put it at 440 kcal from those macros, the
/// plate's carbs read 130 g, and asking the assistant to fix it renamed it a thigh and kept every wrong number.
@MainActor
final class MacroFixTests: XCTestCase {
    private let bad: JSON = ["name": "Chicken breast, raw", "amount": "234 g", "grams": 234.0, "kcal": 229.0, "protein_g": 53.0, "carbs_g": 53.0, "fat_g": 2.0]

    /// A recipe's ingredient: right calories and protein, impossible carbs, takes the table's numbers.
    func testRecipeChickenLosesTheCarbs() {
        let x: JSON = FoodReference.checked([bad]).items[0]
        XCTAssertLessThan(num(x["carbs_g"]) ?? 99, 1)
        XCTAssertEqual(num(x["kcal"]) ?? 0, 229, accuracy: 25)
        XCTAssertEqual(num(x["protein_g"]) ?? 0, 53, accuracy: 4)
    }

    /// A card's part: the calories stand, the macros come from the table, the plate's totals follow, and it says so.
    func testCardPartTakesTheTablesMacros() {
        let part: JSON = bad
        let udon: JSON = ["name": "Udon noodles, cooked", "grams": 254.0, "kcal": 276.0, "protein_g": 8.0, "carbs_g": 54.0, "fat_g": 1.0, "src": "label", "numbers_from": "label"]
        let e: JSON = ["name": "Miso chicken udon", "kcal_total": 505.0, "protein_g": 61.0, "carbs_g": 107.0, "fat_g": 3.0, "parts": [part, udon]]
        let out: JSON = Assistant.sane(e)
        let chicken: JSON = CheatDays.list(out["parts"])[0]
        XCTAssertEqual(num(chicken["kcal"]), 229, "the calories were right, so they stand")
        XCTAssertLessThan(num(chicken["carbs_g"]) ?? 99, 1)
        XCTAssertEqual(num(out["carbs_g"]) ?? 0, 54, accuracy: 1, "the plate's carbs without the chicken's 53")
        XCTAssertTrue((out["flags"] as? [String] ?? []).contains { $0.contains("from the food table") })
        XCTAssertFalse((out["flags"] as? [String] ?? []).contains { $0.contains("440") }, "not put up to fit the wrong carbs")
    }

    /// A remade recipe never copies an earlier part whose numbers were wrong, even at the same weight.
    func testRemadeRecipeDoesntCopyTheWrongChicken() {
        var flagged: JSON = bad
        flagged["flagged"] = true
        let thigh: JSON = ["name": "Chicken thigh, raw, skinless", "grams": 234.0, "kcal": 243.0, "protein_g": 44.7, "carbs_g": 0.0, "fat_g": 7.0]
        let kept: JSON = Assistant.steadyRecipe([thigh], asked: [thigh], earlier: [flagged])[0]
        XCTAssertEqual(num(kept["carbs_g"]), 0)
        XCTAssertEqual(num(kept["kcal"]), 243)
        // and not when it wasn't flagged either: its numbers don't add up
        let alsoKept: JSON = Assistant.steadyRecipe([thigh], asked: [thigh], earlier: [bad])[0]
        XCTAssertEqual(num(alsoKept["carbs_g"]), 0)
    }

    func testTheProteinDishWarningNamesTheDish() {
        let items: [JSON] = [["name": "Brownie", "kcal": 400.0, "protein_g": 4.0]]
        XCTAssertEqual(FoodReference.protein(promisedBy: "Protein brownie", in: items), "This is called Protein brownie but only 4% of its calories are protein.")
    }
}
