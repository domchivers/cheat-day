import XCTest
@testable import CheatDays

/// How a reel sits above the comment bar (29 Nov): close to that space's shape it fills, cropped evenly; further off
/// it's shown whole. Decided once, so pinching the screen clear never changes it.
final class ReelLayoutTests: XCTestCase {
    // an iPhone 15/16-sized screen, less the strip holding the comment bar
    let room = CGSize(width: 393, height: 852 - ReelsView.barHeight)

    func testNineBySixteenAndPhoneShapedClipsFill() {
        XCTAssertTrue(ReelsView.fills(aspect: 9.0 / 16.0, in: room))
        XCTAssertTrue(ReelsView.fills(aspect: 0.4615, in: room), "the post 1 reel, screen-shaped")
    }

    func testSquarerClipsAreShownWhole() {
        XCTAssertFalse(ReelsView.fills(aspect: 0.62, in: room))
        XCTAssertFalse(ReelsView.fills(aspect: 0, in: room))
    }
}
