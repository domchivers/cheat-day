import XCTest
@testable import CheatDays

/// A diet or no-sugar drink never takes a sugared entry's numbers, and totals they gave for a meal stay theirs
/// (5 Dec: the owner's KFC pack, 1,050 kcal they gave, came back as 1,095 with their Sunkist No Sugar as full-sugar cola).
final class SugarClashTests: XCTestCase {
    func testDietDrinkSugaredEntryClashes() {
        XCTAssertTrue(Assistant.sugarClash("Soft drink, diet lemon", "Soft drink, cola flavour"))
        XCTAssertTrue(Assistant.sugarClash("Sunkist No Sugar", "Soft drink, fruit flavours"))
        XCTAssertTrue(Assistant.sugarClash("Pepsi Max", "Soft drink, cola flavour"))
        XCTAssertTrue(Assistant.sugarClash("Lemonade", "Soft drink, fruit flavours, intense sweetened or diet"))
        XCTAssertTrue(Assistant.sugarClash("Soft drink, diet", "Carbonated beverage or soft drink, without fruit, with sugar(s) and with sweetener(s)"))
    }

    func testSameSideMatches() {
        XCTAssertFalse(Assistant.sugarClash("Soft drink, diet lemon", "Soft drink, fruit flavours, intense sweetened or diet"))
        XCTAssertFalse(Assistant.sugarClash("Coke", "Soft drink, cola flavour"))
        XCTAssertFalse(Assistant.sugarClash("Chicken burger, crumbed, fried", "Chicken burger, takeaway"))
        XCTAssertFalse(Assistant.sameFood("Soft drink, diet lemon", "Soft drink, cola flavour"))
    }

    func testStatedKcal() {
        XCTAssertEqual(Assistant.statedKcal("KFC pack + mousse\n1,050 kcal · 43 g protein"), [1050])
        XCTAssertEqual(Assistant.statedKcal("about 4184 kJ"), [1000])
        XCTAssertEqual(Assistant.statedKcal("125g beef hotpot rolls"), [])
    }
}
