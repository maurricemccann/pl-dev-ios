import XCTest
@testable import PLDevCore

final class SwipePagesTests: XCTestCase {
    func testPositionFollowsTheFingerAndStopsAtTheEnds() {
        XCTAssertEqual(SwipePages.position(page: 2, drag: -100, width: 400, in: 2...6), 2.25)
        XCTAssertEqual(SwipePages.position(page: 2, drag: 100, width: 400, in: 2...6), 2)
        XCTAssertEqual(SwipePages.position(page: 2, drag: -900, width: 400, in: 2...6), 3)
        XCTAssertEqual(SwipePages.position(page: 1, drag: -100, width: 400, in: 0...1), 1)
        XCTAssertEqual(SwipePages.position(page: 3, drag: 0, width: 0, in: 2...6), 3)
    }
    func testReleaseAlwaysLandsOnAPage() {
        XCTAssertEqual(SwipePages.settle(page: 3, predicted: -200, width: 400, in: 2...6), 4)
        XCTAssertEqual(SwipePages.settle(page: 3, predicted: 200, width: 400, in: 2...6), 2)
        XCTAssertEqual(SwipePages.settle(page: 3, predicted: -100, width: 400, in: 2...6), 3)
        XCTAssertEqual(SwipePages.settle(page: 2, predicted: 900, width: 400, in: 2...6), 2)
        XCTAssertEqual(SwipePages.settle(page: 6, predicted: -900, width: 400, in: 2...6), 6)
    }
}
