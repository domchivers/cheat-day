import XCTest
import SwiftUI
@testable import CheatDays

/// The app's own text size (13 Dec): Match phone follows the iPhone up to Extra large, and the named sizes are fixed.
final class TextSizeTests: XCTestCase {
    func testMatchPhoneStopsAtExtraLarge() {
        XCTAssertEqual(TextSize.size("system", phone: .medium), .medium)
        XCTAssertEqual(TextSize.size("system", phone: .xxxLarge), .xxxLarge)
        XCTAssertEqual(TextSize.size("system", phone: .accessibility5), TextSize.top)
        XCTAssertEqual(TextSize.size("", phone: .accessibility3), TextSize.top)
    }

    func testNamedSizesIgnoreThePhone() {
        XCTAssertEqual(TextSize.size("standard", phone: .accessibility5), .large)
        XCTAssertEqual(TextSize.size("large", phone: .xSmall), .xxLarge)
        XCTAssertEqual(TextSize.size("xlarge", phone: .large), .accessibility1)
        XCTAssertEqual(TextSize.name("xlarge"), "Extra large")
        XCTAssertEqual(TextSize.name("nonsense"), "Match phone")
    }
}
