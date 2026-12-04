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

    func testMoonPhases() {
        // 2024-04-08 18:21 UTC, the eclipse: new moon, standing with the sun. 2024-04-23 23:49 UTC: full. 2024-04-15 19:13 UTC: first quarter.
        let eclipse = Date(timeIntervalSince1970: 1_712_600_460)
        let m = SunSky.moon(lat: lat, lon: lon, at: eclipse)
        XCTAssertLessThan(m.lit, 0.02)
        XCTAssertEqual(m.place.altitude, SunSky.altitude(lat: lat, lon: lon, at: eclipse), accuracy: 2)
        XCTAssertGreaterThan(SunSky.moon(lat: lat, lon: lon, at: Date(timeIntervalSince1970: 1_713_916_140)).lit, 0.98)
        let quarter = SunSky.moon(lat: lat, lon: lon, at: Date(timeIntervalSince1970: 1_713_208_380))
        XCTAssertEqual(quarter.lit, 0.5, accuracy: 0.03)
        XCTAssertTrue(quarter.waxing)
    }

    func testStarsHoldForANightAndChangeTheNext() {
        XCTAssertEqual(SunSky.stars(seed: 20261204).map(\.x), SunSky.stars(seed: 20261204).map(\.x))
        XCTAssertNotEqual(SunSky.stars(seed: 20261204).map(\.x), SunSky.stars(seed: 20261205).map(\.x))
        XCTAssertEqual(SunSky.starStrength(sunAltitude: 10), 0)
        XCTAssertEqual(SunSky.starStrength(sunAltitude: -30), 1)
    }

    func testTwoLooksADayApartDiffer() {
        let t = Date(timeIntervalSince1970: 1_796_000_000)
        XCTAssertNotEqual(SunSky.altitude(lat: lat, lon: lon, at: t), SunSky.altitude(lat: lat, lon: lon, at: t.addingTimeInterval(86400)))
    }
}
