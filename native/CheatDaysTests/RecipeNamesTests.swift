import XCTest
@testable import CheatDays

/// The recipe search in other languages (22 Dec).
@MainActor
final class RecipeNamesTests: XCTestCase {
    private func names(_ q: String) async -> [String] {
        let b = RecipeBook.shared
        await b.ensure()
        return await b.search(q).map { $0.name }
    }

    func testEveryLanguageCoversTheWholeBook() async throws {
        let b = RecipeBook.shared
        await b.ensure()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "recipe-names", withExtension: "json"))
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String]])
        XCTAssertGreaterThanOrEqual(top.count, 3)
        for (lang, l) in top { XCTAssertEqual(l.count, b.recipes.count, lang) }
    }

    func testChickenInOtherLanguages() async {
        for q in ["鸡", "鸡肉", "雞肉", "닭고기", "치킨"] {
            let n = await names(q)
            XCTAssertGreaterThan(n.count, 20, q)
        }
    }

    func testEitherWayOfWritingChinese() async {
        let a = await names("红烧肉"), b = await names("紅燒肉")
        XCTAssertFalse(a.isEmpty)
        XCTAssertEqual(a, b)
    }

    func testADishFromElsewhere() async {
        for q in ["披萨", "피자", "ピザ"] {
            let n = await names(q)
            XCTAssertTrue(n.contains { $0.lowercased().contains("pizza") }, q)
        }
    }

    func testTheNameItWasFoundByIsShown() async {
        let b = RecipeBook.shared
        await b.ensure()
        let hits = await b.search("피자")
        XCTAssertTrue(hits.contains { (b.foundBy[$0.id] ?? "").contains("피자") })
        // found by its own name, it shows that, as before
        let own = await b.search("불고기")
        XCTAssertFalse(own.isEmpty)
        XCTAssertNil(own.first { $0.local.contains("불고기") && b.foundBy[$0.id] != nil })
    }

    func testOneCharacterIsAWordOnlyInSomeWriting() {
        XCTAssertTrue(RecipeNames.enough("鸡")); XCTAssertTrue(RecipeNames.enough("닭"))
        XCTAssertFalse(RecipeNames.enough("c")); XCTAssertTrue(RecipeNames.enough("ch"))
    }

    /// Vietnamese with its accents is what was meant: "gà" is chicken, not every name with "ga" in it.
    func testAShortWordStartsAWord() {
        XCTAssertTrue(RecipeNames.has("ga ran muoi tieu", "ga"))
        XCTAssertFalse(RecipeNames.has("yoga", "ga"))
        XCTAssertTrue(RecipeNames.has("sußkartoffel", "kartoffel"))
        XCTAssertTrue(RecipeNames.has("宫保鸡丁", "鸡"))
    }

    func testAccentsTypedAreMeant() async {
        let b = RecipeBook.shared
        await b.ensure()
        let hits = await b.search("phở")
        XCTAssertFalse(hits.isEmpty)
        for h in hits { if let n = b.foundBy[h.id] { XCTAssertTrue(n.lowercased().contains("phở"), n) } }
    }

    /// An English word finds English names only, as before.
    func testEnglishStaysEnglish() async {
        let b = RecipeBook.shared
        await b.ensure()
        let hits = await b.search("chicken")
        XCTAssertEqual(hits.count, 60)
        XCTAssertTrue(b.foundBy.isEmpty)
    }

    func testEnglishStillWorks() async {
        let n = await names("bibimbap")
        XCTAssertFalse(n.isEmpty)
        let slip = await names("bibimbop")
        XCTAssertFalse(slip.isEmpty)
    }
}
