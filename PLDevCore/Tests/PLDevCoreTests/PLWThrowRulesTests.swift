import XCTest
@testable import PLDevCore

final class PLWThrowRulesTests: XCTestCase {
    private let hand = SIMD3<Float>(0, 1, 0), ahead = SIMD3<Float>(0, 0, -1)

    func testTheMiddleOfTheViewBeatsTheNearerThingAtItsEdge() {
        let things = [SIMD3<Float>(2.4, 1, -6), SIMD3<Float>(0, 1, -9)]
        XCTAssertEqual(PLWThrow.rank(from: hand, look: ahead, things: things).first, 1)
    }

    func testBehindHimAndOutOfReachAreNeverAimedAt() {
        let things = [SIMD3<Float>(0, 1, 5), SIMD3<Float>(0, 1, -PLWThrow.range - 1), SIMD3<Float>(9, 1, -2)]
        XCTAssertTrue(PLWThrow.rank(from: hand, look: ahead, things: things).isEmpty)
    }

    func testSomethingAtHisSideWithinArmsReachStillCounts() {
        XCTAssertEqual(PLWThrow.rank(from: hand, look: ahead, things: [SIMD3<Float>(1.5, 1, -1.5)]), [0])
    }

    func testAFastDreamCannotPassThroughASmallThing() {
        let a = SIMD3<Float>(0, 1, 0), b = SIMD3<Float>(0, 1, -1)
        XCTAssertTrue(PLWThrow.touches(from: a, to: b, centre: SIMD3<Float>(0.2, 1, -0.5), radius: 0.1))
        XCTAssertFalse(PLWThrow.touches(from: a, to: b, centre: SIMD3<Float>(1, 1, -0.5), radius: 0.3))
        XCTAssertTrue(PLWThrow.touches(from: a, to: a, centre: SIMD3<Float>(0, 1.3, 0), radius: 0.1))
    }
}
