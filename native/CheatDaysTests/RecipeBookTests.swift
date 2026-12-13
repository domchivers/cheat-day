import XCTest
@testable import CheatDays

/// The recipe book (2 Dec): found on the phone with no AI, the same picks the PC's match-lite.js makes, and typed
/// changes to a recipe card done here.
@MainActor
final class RecipeBookTests: XCTestCase {
    private func book() async -> RecipeBook {
        let b = RecipeBook.shared
        await b.ensure()
        return b
    }

    func testTheBookLoads() async {
        let b = await book()
        XCTAssertGreaterThan(b.recipes.count, 4900)
        XCTAssertEqual(b.groups.count, 63)
        XCTAssertTrue(b.recipes.allSatisfy { !$0.ings.isEmpty && $0.kcal > 0 })
    }

    func testAKoreanChickenDinnerComesFromTheBook() async {
        let b = await book()
        let f = b.find("Something Korean with chicken for dinner?", left: 750)
        XCTAssertEqual(f.verdict, .book)
        XCTAssertEqual(f.top.first.map { b.groups[$0.recipe.group] }, "Korean")
    }

    func testQuestionsAndVagueOnesGoToTheAI() async {
        let b = await book()
        for q in ["Something comforting for a cold night", "What goes well with roast lamb?", "Can I have pizza tonight and still fit my calories?"] {
            XCTAssertEqual(b.find(q, left: 750).verdict, .ai, q)
        }
    }

    func testVegetarianNeverHasMeatOrFish() async {
        let b = await book()
        let f = b.find("High protein vegetarian lunch", left: 750)
        XCTAssertFalse(f.top.isEmpty)
        XCTAssertTrue(f.top.allSatisfy { $0.recipe.veg })
        let fishy = ["prawn", "fish", "salmon", "tuna", "bream", "sea bass", "chicken thigh", "chicken breast", "beef", "pork", "lamb shoulder", "lamb leg"]
        for h in f.top { XCTAssertFalse(h.recipe.ings.contains { i in fishy.contains { i.name.lowercased().contains($0) } }, h.recipe.name) }
    }

    func testProteinTargetsAreMetOrToppedUp() async {
        let b = await book()
        let f = b.find("Something with salmon, 40g protein, under 550 calories", left: 750)
        XCTAssertNotEqual(f.verdict, .ai)
        guard let best = f.top.first else { return XCTFail("nothing found") }
        XCTAssertGreaterThanOrEqual(best.p, 39.5)
        XCTAssertLessThanOrEqual(best.kcal, 550)
        // the top-up shows on the card, and the card adds up to what was promised
        let card = b.card(best)
        let ings = list(card.recipe["ingredients"]), n = max(1, num(card.recipe["portions"]) ?? 1)
        XCTAssertEqual(ings.reduce(0) { $0 + (num($1["protein_g"]) ?? 0) } / n, best.p, accuracy: 1)
    }

    func testLogsStayLogs() async {
        let b = await book()
        for q in ["I had a laksa for lunch", "2 eggs on toast and a flat white", "Chicken and rice for dinner"] { XCTAssertFalse(b.wantsRecipe(q), q) }
        for q in ["Thinking something using chicken breast, peppers and onions Korean for dinner??", "What can I make with beef mince?", "A recipe for laksa"] { XCTAssertTrue(b.wantsRecipe(q), q) }
    }

    /// 13 Dec: swaps said under a recipe card were answered with a different recipe from the book.
    func testUnderARecipeOnlyANamedDishIsAnotherRecipe() async {
        let b = RecipeBook.shared
        await b.ensure()
        let said = "Have no Thai basil, have coriander and mint. And no corn starch and thinking of using chicken breast"
        XCTAssertTrue(b.wantsRecipe(said))   // the word list still says yes: the card on screen is what stops it
        XCTAssertFalse(b.namesAnother(said, than: "Salt and pepper chicken"))
        XCTAssertFalse(b.namesAnother("thinking of making the salt and pepper chicken with pork", than: "Salt and pepper chicken (chicken breast, coriander and mint)"))
        XCTAssertTrue(b.namesAnother("Something else, maybe the chicken parmigiana?", than: "Salt and pepper chicken"))
    }

    func testTypedChangesToACard() {
        let rc: JSON = ["name": "Spicy stir-fried chicken", "portions": 3.0, "steps": ["Add the rice cakes."], "ingredients": [
            ["name": "chicken thigh fillet, skinless", "grams": 600.0, "kcal": 624.0, "protein_g": 114.6, "carbs_g": 0.0, "fat_g": 18.0],
            ["name": "tteok, rice cake", "grams": 120.0, "kcal": 287.0, "protein_g": 4.6, "carbs_g": 61.2, "fat_g": 1.8],
            ["name": "spring onion", "grams": 20.0, "kcal": 6.0, "protein_g": 0.3, "carbs_g": 0.9, "fat_g": 0.0],
            ["name": "onion", "grams": 100.0, "kcal": 33.0, "protein_g": 1.3, "carbs_g": 5.8, "fat_g": 0.0]
        ] as [JSON]]
        let out = RecipeEdit.apply(rc, "no rice cakes")
        XCTAssertEqual(list(out?.recipe["ingredients"])[1]["removed"] as? Bool, true)
        let more = RecipeEdit.apply(rc, "double the chicken")
        XCTAssertEqual(num(list(more?.recipe["ingredients"])[0]["grams"]), 1200)
        let four = RecipeEdit.apply(rc, "for 4 people")
        XCTAssertEqual(num(four?.recipe["portions"]), 4)
        // "onion" means the onion, not the spring onion
        XCTAssertEqual(RecipeEdit.which("onion", in: list(rc["ingredients"])), 3)
        // chicken for tofu changes the cooking: that's for the AI
        XCTAssertNil(RecipeEdit.apply(rc, "swap the chicken for tofu"))
        XCTAssertNil(RecipeEdit.apply(rc, "what wine goes with this?"))
    }
}
