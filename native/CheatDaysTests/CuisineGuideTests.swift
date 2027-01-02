import XCTest
@testable import CheatDays

/// What to order at a kind of place (2 Jan): when the guide goes along, and that it is in the app.
final class CuisineGuideTests: XCTestCase {
    func testTheGuideGoesWithTheCuisineTheyAskAbout() {
        let route: JSON = ["cuisine": "chinese"]
        XCTAssertEqual(CuisineGuide.asked(route), "chinese")
        let said: String = CuisineGuide.prompt(route) ?? ""
        XCTAssertTrue(said.contains("niu rou lamian"))
        XCTAssertTrue(said.hasSuffix(CuisineGuide.shape))
        for c in ["korean", "japanese", "indian", "thai", "vietnamese", "malaysian"] {
            let other: JSON = ["cuisine": c]
            XCTAssertTrue((CuisineGuide.prompt(other) ?? "").hasPrefix(CuisineGuide.lead), c)
        }
        // a cuisine with no guide yet still gets the shape of the answer
        let lebanese: JSON = ["cuisine": "other"]
        XCTAssertEqual(CuisineGuide.prompt(lebanese), CuisineGuide.shape)
    }

    func testNothingGoesAlongWhenTheyAreNotAskingThat() {
        let none: JSON = ["cuisine": "none"]
        let empty: JSON = [:]
        XCTAssertNil(CuisineGuide.prompt(none))
        XCTAssertNil(CuisineGuide.prompt(empty))
        XCTAssertNil(CuisineGuide.prompt(nil))
    }
}
