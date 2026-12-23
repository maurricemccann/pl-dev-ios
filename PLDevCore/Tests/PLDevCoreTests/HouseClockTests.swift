import XCTest
@testable import PLDevCore

/// What the PC sends is said as a clock reads it, Pacific and 12-hour; what is not a stamp is never guessed.
final class HouseClockTests: XCTestCase {
    func testAStampReadsAsAClock() {
        XCTAssertEqual(HouseClock.said("2026-12-23T12:21:44+00:00"), "Dec 23, 4:21 AM")
        XCTAssertEqual(HouseClock.said("2026-12-22T17:33:35.451Z"), "Dec 22, 9:33 AM")
        XCTAssertEqual(HouseClock.said("2026-12-23T04:07:13-08:00"), "Dec 23, 4:07 AM")
        XCTAssertEqual(HouseClock.said("2026-07-01T19:00:00Z"), "Jul 1, 12:00 PM")
    }

    func testABareDateAndAnythingElse() {
        XCTAssertEqual(HouseClock.said("2027-01-05 11:25 PM PST (the grant)"), "Jan 5, 2027")
        XCTAssertEqual(HouseClock.said("Monday"), "Monday")
        XCTAssertEqual(HouseClock.said(""), HouseClock.said(nil))
    }
}
