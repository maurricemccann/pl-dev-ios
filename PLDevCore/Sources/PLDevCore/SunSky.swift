import Foundation

/// Live sky (spec `Plans/SPEC — PL DEV LIVE SKY GROUND (S361).md`, his "Build both phase 1s" then "Phase 2s now" 12-04): the
/// sun and moon where he stands, computed on the phone (no network, no key), and the sky they make for Home's ground.
public enum SunSky {
    /// Where a body stands in his sky: altitude in degrees above the horizon, hour angle in radians (negative = still rising, east).
    public struct Place: Equatable, Sendable { public let altitude: Double; public let hourAngle: Double }

    private static let rad = Double.pi / 180
    private static func days(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545 }   // since J2000
    private static func sunLongitude(_ d: Double) -> Double {
        let g = (357.528 + 0.9856003 * d) * rad
        return (280.460 + 0.9856474 * d + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
    }

    /// Ecliptic longitude and latitude (radians) to his sky.
    private static func place(lambda: Double, beta: Double, d: Double, lat: Double, lon: Double) -> Place {
        let eps = (23.439 - 0.0000004 * d) * rad
        let ra = atan2(sin(lambda) * cos(eps) - tan(beta) * sin(eps), cos(lambda))
        let dec = asin(sin(beta) * cos(eps) + cos(beta) * sin(eps) * sin(lambda))
        var ha = ((280.46061837 + 360.98564736629 * d) * rad + lon * rad - ra).truncatingRemainder(dividingBy: 2 * .pi)
        if ha > .pi { ha -= 2 * .pi } else if ha < -.pi { ha += 2 * .pi }
        let alt = asin(sin(lat * rad) * sin(dec) + cos(lat * rad) * cos(dec) * cos(ha)) / rad
        return Place(altitude: alt, hourAngle: ha)
    }

    /// The sun (low-precision solar position, good to about half a degree).
    public static func sun(lat: Double, lon: Double, at date: Date) -> Place {
        let d = days(date)
        return place(lambda: sunLongitude(d), beta: 0, d: d, lat: lat, lon: lon)
    }

    public static func altitude(lat: Double, lon: Double, at date: Date) -> Double { sun(lat: lat, lon: lon, at: date).altitude }

    public struct Moon: Equatable, Sendable { public let place: Place; public let lit: Double; public let waxing: Bool }

    /// The moon (low-precision, about a degree) and how much of it is lit, 0 new to 1 full.
    public static func moon(lat: Double, lon: Double, at date: Date) -> Moon {
        let d = days(date)
        let m = (134.963 + 13.064993 * d) * rad, f = (93.272 + 13.229350 * d) * rad
        let lambda = (218.316 + 13.176396 * d) * rad + 6.289 * rad * sin(m)
        let age = (lambda - sunLongitude(d)).truncatingRemainder(dividingBy: 2 * .pi)
        let a = age < 0 ? age + 2 * .pi : age
        return Moon(place: place(lambda: lambda, beta: 5.128 * rad * sin(f), d: d, lat: lat, lon: lon), lit: (1 - cos(a)) / 2, waxing: a < .pi)
    }

    /// How strongly the stars show, 0 by day to 1 in full night (sun below -18).
    public static func starStrength(sunAltitude: Double) -> Double { min(1, max(0, (-sunAltitude - 4) / 14)) }

    public struct RGB: Equatable, Sendable {
        public let r, g, b: Double
        public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
        public func scaled(_ k: Double) -> RGB { RGB(r * k, g * k, b * k) }
        /// WCAG relative luminance.
        public var luminance: Double {
            func ch(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)
        }
        public static func contrast(_ a: RGB, _ b: RGB) -> Double {
            let (hi, lo) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
            return (hi + 0.05) / (lo + 0.05)
        }
    }

    /// The sky at one sun height, drawn the way Apple's sky wallpapers are: the zenith colour at the top, the horizon colour
    /// low down, and a darkening (`scrim`, 0 to 1) over the icon area so his grey app labels stay at least 3.6:1, as readable
    /// as on his curve wallpaper (measured from his 12-04 1:52 PM screenshot). The top strip behind the title stays bright.
    public struct Sky: Equatable, Sendable { public let zenith, horizon: RGB; public let scrim: Double }

    /// Night, nautical dusk, civil dusk, sunset, golden hour, day, high day (his ruling 12-04: "do like Apple's sky wallpaper").
    public static let skies: [(alt: Double, sky: Sky)] = [
        (-18, Sky(zenith: RGB(0.01, 0.015, 0.04), horizon: RGB(0.03, 0.04, 0.09), scrim: 0)),
        (-10, Sky(zenith: RGB(0.03, 0.05, 0.14), horizon: RGB(0.12, 0.14, 0.30), scrim: 0)),
        (-4, Sky(zenith: RGB(0.08, 0.10, 0.26), horizon: RGB(0.55, 0.30, 0.40), scrim: 0.52)),
        (0, Sky(zenith: RGB(0.18, 0.20, 0.42), horizon: RGB(0.95, 0.45, 0.30), scrim: 0.70)),
        (6, Sky(zenith: RGB(0.28, 0.42, 0.68), horizon: RGB(0.98, 0.72, 0.42), scrim: 0.78)),
        (20, Sky(zenith: RGB(0.16, 0.38, 0.75), horizon: RGB(0.62, 0.78, 0.92), scrim: 0.78)),
        (50, Sky(zenith: RGB(0.10, 0.32, 0.72), horizon: RGB(0.55, 0.74, 0.92), scrim: 0.76)),
    ]

    public static func sky(altitude: Double) -> Sky {
        guard let first = skies.first, let last = skies.last else { return Sky(zenith: RGB(0, 0, 0), horizon: RGB(0, 0, 0), scrim: 0) }
        if altitude <= first.alt { return first.sky }
        if altitude >= last.alt { return last.sky }
        for (lo, hi) in zip(skies, skies.dropFirst()) where altitude <= hi.alt {
            let f = (altitude - lo.alt) / (hi.alt - lo.alt)
            func m(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
            func c(_ a: RGB, _ b: RGB) -> RGB { RGB(m(a.r, b.r), m(a.g, b.g), m(a.b, b.b)) }
            return Sky(zenith: c(lo.sky.zenith, hi.sky.zenith), horizon: c(lo.sky.horizon, hi.sky.horizon), scrim: m(lo.sky.scrim, hi.sky.scrim))
        }
        return last.sky
    }

    /// A star field that is the same all of one night and new the next: unit-square positions and sizes from the night's date.
    public static func stars(seed: Int, count: Int = 90) -> [(x: Double, y: Double, size: Double)] {
        var s = UInt64(truncatingIfNeeded: seed) &* 6364136223846793005 &+ 1442695040888963407
        func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
        return (0..<count).map { _ in (next(), next() * 0.75, 0.6 + next() * 1.8) }   // the top three quarters: the sky, not the dock
    }
}
