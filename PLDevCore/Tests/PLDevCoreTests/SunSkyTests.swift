import XCTest
@testable import PLDevCore

final class SunSkyTests: XCTestCase {
    // Southern California, June solstice: noon sun near 90 - 34.4 + 23.4 = 79 degrees; midnight near -32.
    private let lat = 34.4, lon = -117.3

    func testSolsticeNoonAndMidnight() {
        let noon = Date(timeIntervalSince1970: 1_782_071_400)        // 2026-06-21 19:50 UTC, about local solar noon
        let midnight = noon.addingTimeInterval(12 * 3600)
        XCTAssertEqual(SunSky.altitude(lat: lat, lon: lon, at: noon), 79, accuracy: 1.5)
        XCTAssertEqual(SunSky.altitude(lat: lat, lon: lon, at: midnight), -32, accuracy: 1.5)
    }

    func testRampEndsAndMiddle() {
        XCTAssertEqual(SunSky.tint(altitude: -40), SunSky.stops.first!.tint)
        XCTAssertEqual(SunSky.tint(altitude: 70), SunSky.stops.last!.tint)
        let horizon = SunSky.tint(altitude: 0)   // halfway between rose and gold
        XCTAssertEqual(horizon.r, 0.70, accuracy: 0.001)
        XCTAssertEqual(horizon.a, 0.35, accuracy: 0.001)
    }

    func testTwoLooksADayApartDiffer() {
        let t = Date(timeIntervalSince1970: 1_796_000_000)
        XCTAssertNotEqual(SunSky.altitude(lat: lat, lon: lon, at: t), SunSky.altitude(lat: lat, lon: lon, at: t.addingTimeInterval(86400)))
    }
}
