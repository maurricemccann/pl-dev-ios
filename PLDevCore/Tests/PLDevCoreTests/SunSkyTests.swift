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

    func testLabelsStayReadableAtEverySunHeight() {
        let grey = SunSky.RGB(142 / 255, 134 / 255, 130 / 255)   // his app labels, read from his 12-04 screenshot
        var alt = -30.0
        while alt <= 70 {
            let s = SunSky.sky(altitude: alt)
            for c in [s.zenith, s.horizon] { XCTAssertGreaterThanOrEqual(SunSky.RGB.contrast(grey, c.scaled(1 - s.scrim)), 3.6, "sun at \(alt)") }
            XCTAssertGreaterThanOrEqual(SunSky.RGB.contrast(SunSky.RGB(1, 1, 1), s.zenith), 4.5, "title at \(alt)")   // the bright top strip
            alt += 0.5
        }
    }

    func testSkyEnds() {
        XCTAssertEqual(SunSky.sky(altitude: -40), SunSky.skies.first!.sky)
        XCTAssertEqual(SunSky.sky(altitude: 80), SunSky.skies.last!.sky)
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
