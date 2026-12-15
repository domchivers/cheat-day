import XCTest
@testable import CheatDays

/// Search forgives a slip (15 Dec: a recipe or a food eaten before only showed when spelt exactly).
final class FuzzyTests: XCTestCase {
    private func hit(_ typed: String, _ text: String) -> Bool { Fuzzy.matches(typed.split(separator: " ").map(String.init), in: text) }

    func testASlipStillFinds() {
        XCTAssertTrue(hit("chiken", "Chicken breast, grilled"))          // a letter missed
        XCTAssertTrue(hit("chickken", "Chicken breast, grilled"))        // one added
        XCTAssertTrue(hit("chicekn", "Chicken breast, grilled"))         // two swapped
        XCTAssertTrue(hit("brocolli", "Broccoli, steamed"))              // two slips in a long word
        XCTAssertTrue(hit("yogurt", "Greek Style Light Natural Yoghurt"))
        XCTAssertTrue(hit("zhajangmian", "Zhajiangmian 炸醬麵"))
        XCTAssertTrue(hit("peanutbutter", "Crunchy Peanut Butter"))
        XCTAssertTrue(hit("protien powder", "Vanilla Milkshake Protein Powder"))
        XCTAssertTrue(hit("creme brulee", "Crème brûlée"))               // accents
        XCTAssertTrue(hit("jianb", "Jianbing"))                          // still typing
        XCTAssertTrue(hit("chiken br", "Chicken breast"))                // a slip, then a word still being typed
    }

    func testOtherFoodsStayOut() {
        XCTAssertFalse(hit("rice", "Diced tomatoes"))                    // short words are only matched as typed
        XCTAssertFalse(hit("beef", "Beetroot salad"))
        XCTAssertFalse(hit("chicken", "Chickpea curry"))
        XCTAssertFalse(hit("salmon", "Salami pizza"))
        XCTAssertFalse(hit("egs", "Eggplant"))                         // short words are only ever matched as typed
        XCTAssertFalse(hit("mikl", "Milk, full cream"))
        XCTAssertFalse(hit("chicken rice", "Chicken breast"))            // every word must be there
    }

    func testDistance() {
        XCTAssertEqual(Fuzzy.distance(Array("chiken".utf8), Array("chicken".utf8), limit: 2), 1)
        XCTAssertEqual(Fuzzy.distance(Array("chicekn".utf8), Array("chicken".utf8), limit: 2), 1)
        XCTAssertEqual(Fuzzy.distance(Array("salmon".utf8), Array("salami".utf8), limit: 3), 3)
        XCTAssertEqual(Fuzzy.distance(Array("abc".utf8), Array("xyzw".utf8), limit: 1), 2)
    }
}
