import XCTest
@testable import PLDevCore

final class SkyWeatherTests: XCTestCase {
    func testOnlyRoundedCoordinatesLeave() {
        let u = SkyWeather.url(lat: 34.4267, lon: -117.3009)?.absoluteString ?? ""
        XCTAssertTrue(u.contains("latitude=34.4&longitude=-117.3&"), u)
        XCTAssertFalse(u.contains("34.42"))
        XCTAssertTrue(u.hasPrefix("https://api.open-meteo.com/"))
    }

    func testReadsCloudRainAndFog() {
        let rain = Data(#"{"current":{"cloud_cover":88,"precipitation":2.0,"weather_code":63}}"#.utf8)
        XCTAssertEqual(SkyWeather.parse(rain), SkyWeather(cloud: 0.88, rain: 0.5, fog: 0))
        let fog = Data(#"{"current":{"cloud_cover":100,"precipitation":0,"weather_code":45}}"#.utf8)
        XCTAssertEqual(SkyWeather.parse(fog), SkyWeather(cloud: 1, rain: 0, fog: 1))
        let clear = Data(#"{"current":{"cloud_cover":0,"precipitation":0,"weather_code":0}}"#.utf8)
        XCTAssertEqual(SkyWeather.parse(clear), .clear)
    }

    func testAnOddAnswerKeepsTheLastSky() {
        XCTAssertNil(SkyWeather.parse(Data(#"{"error":true,"reason":"bad"}"#.utf8)))
        XCTAssertNil(SkyWeather.parse(Data("not json".utf8)))
    }
}
