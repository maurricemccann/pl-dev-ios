import Foundation

/// Live sky weather (his ruling 12-04: "Open-Meteo, rounded"): the sky's clouds, rain and fog from Open-Meteo's free forecast
/// (no key, no account). Only his home rounded to one decimal (about 10 km) ever leaves the phone, at most once every 30 minutes.
public struct SkyWeather: Equatable, Sendable, Codable {
    /// 0 clear to 1 overcast; 0 to 1 how hard it rains (or snows); 0 to 1 fog.
    public let cloud: Double, rain: Double, fog: Double
    public init(cloud: Double, rain: Double, fog: Double) { self.cloud = cloud; self.rain = rain; self.fog = fog }

    public static let clear = SkyWeather(cloud: 0, rain: 0, fog: 0)

    /// The request, with the coordinates rounded before they are written into it.
    public static func url(lat: Double, lon: Double) -> URL? {
        func r(_ v: Double) -> String { String(format: "%.1f", (v * 10).rounded() / 10) }
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(r(lat))&longitude=\(r(lon))&current=cloud_cover,precipitation,weather_code")
    }

    /// Reads Open-Meteo's `current` block. nil when the answer is not that shape, so the caller keeps the last good sky.
    public static func parse(_ data: Data) -> SkyWeather? {
        struct Answer: Decodable {
            struct Current: Decodable { let cloud_cover: Double?; let precipitation: Double?; let weather_code: Int? }
            let current: Current?
        }
        guard let c = (try? JSONDecoder().decode(Answer.self, from: data))?.current, let cover = c.cloud_cover else { return nil }
        let code = c.weather_code ?? 0
        let wet = (51...67).contains(code) || (71...86).contains(code) || code >= 95   // WMO codes: drizzle, rain, snow, showers, storm
        let rain = wet ? max(0.35, min(1, (c.precipitation ?? 0) / 4)) : 0
        return SkyWeather(cloud: min(1, max(0, cover / 100)), rain: rain, fog: code == 45 || code == 48 ? 1 : 0)
    }
}
