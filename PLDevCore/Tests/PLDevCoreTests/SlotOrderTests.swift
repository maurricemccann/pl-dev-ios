import XCTest
@testable import PLDevCore

final class SlotOrderTests: XCTestCase {
    func testNoPassesKeepsOrder() {
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: [:]), ["a", "b", "c"])
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: ["c": 1]), ["a", "b", "c"])
    }
    func testTwoPassesLiftOnePlace() {
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: ["c": 2]), ["a", "c", "b"])
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: ["c": 3]), ["a", "c", "b"])
    }
    func testFourPassesLiftTwoAndStopAtTheTop() {
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: ["c": 4]), ["c", "a", "b"])
        XCTAssertEqual(SlotOrder.aged(["a", "b", "c"], passes: ["b": 10]), ["b", "a", "c"])
    }
    func testPassesCountOnlyFiredRecentWaiting() {
        let log: [(id: String, at: Double)] = [("a", 100), ("a", 200), ("a", 900), ("b", 150), ("gone", 150), ("a", -400_000)]
        let p = SlotOrder.passes(log: log, now: 500, waiting: ["a", "b"])
        XCTAssertEqual(p, ["a": 2, "b": 1])
    }
}
