import XCTest
@testable import CheatDays

/// How dishes come (2 Jan): which ones a message names (the same cases as tools/ai-test/served-check.js), and the two
/// faults from the biang biang chat.
final class ServedDishesTests: XCTestCase {
    private func named(_ s: String) -> [String] { ServedDishes.named(in: s).map { (d: ServedDishes.Dish) -> String in d.name } }

    func testTheDishesAMessageNames() {
        XCTAssertGreaterThan(ServedDishes.all.count, 140)
        XCTAssertEqual(named("had the spicy beef biang biang noodles"), ["Biang biang noodles, spicy beef"])
        XCTAssertEqual(named("biang biang noodles"), ["Biangbiang noodles"])
        XCTAssertEqual(named("Signature Sliced Beef with Chili Oil, Spiced Eggs"), ["Sliced beef in chilli oil"])
        XCTAssertEqual(named("a bowl of ph\u{1EDF} b\u{00F2}"), ["Pho, beef"])
        XCTAssertEqual(named("tonkotsu ramen and gyoza"), ["Ramen, tonkotsu"])
        XCTAssertEqual(named("chicken pad thai"), ["Pad thai, chicken"])
    }

    func testPlainFoodNamesNoDish() {
        for s in ["chicken and rice", "steak and chips", "rice and chicken curry", "butter, chicken, rice", "kimchi", "toast with butter", "half a chicken breast", "beef noodle soup", "salmon and rice", ""] {
            XCTAssertEqual(named(s), [], s)
            XCTAssertEqual(ServedDishes.prompt(s), "", s)
        }
    }

    func testWhatTheAssistantIsTold() {
        let said: String = ServedDishes.prompt("had the spicy beef biang biang noodles")
        XCTAssertTrue(said.contains(ServedDishes.lead))
        XCTAssertTrue(said.contains("braised beef shin 110 g"), said)
        XCTAssertTrue(said.contains("Usually left:"), said)
    }

    /// Cubed and sliced beef, both braised: taking an egg off renamed the sliced one as the cubed.
    func testTwoCutsOfTheSameBeefKeepTheirNames() {
        let cubed: JSON = ["name": "Beef, braised, cubed", "grams": 90, "kcal": 161, "protein_g": 32.9, "carbs_g": 0, "fat_g": 3.1, "src": "afcd"]
        let sliced: JSON = ["name": "Beef, sliced, braised", "grams": 120, "kcal": 215, "protein_g": 43.8, "carbs_g": 0, "fat_g": 4.2, "src": "afcd"]
        let first: JSON = ["kcal_total": 376, "parts": [cubed, sliced]]
        let parts: [JSON] = CheatDays.list(Assistant.steady(first, earlier: [first])["parts"])
        XCTAssertEqual(parts.map { (p: JSON) -> String in str(p["name"]) }, ["Beef, braised, cubed", "Beef, sliced, braised"])
        XCTAssertEqual(num(parts[1]["kcal"]) ?? 0, 215, accuracy: 1)
    }

    /// "Updated to one egg" is about the card, and stays; only being on the list already is a false claim.
    func testWhatAFollowUpChangedIsSaid() {
        let eggs: JSON = ["kind": "estimate", "reply": "Updated to one egg, so that's 78 kcal less. Check it below and tap Add to put it on today's list."]
        XCTAssertTrue(str(Assistant.saneEdit(eggs)["reply"]).contains("Updated to one egg"))
        let claimed: JSON = ["kind": "estimate", "reply": "One egg it is. I've logged it for you."]
        let out: String = str(Assistant.saneEdit(claimed)["reply"])
        XCTAssertTrue(out.contains("One egg it is."))
        XCTAssertFalse(out.contains("logged"))
        XCTAssertFalse(Assistant.claimsListed("Removed one egg from the card."))
        XCTAssertTrue(Assistant.claimsListed("Added to today's list."))
    }
}
