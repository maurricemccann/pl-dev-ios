import Foundation

/// Live sky (spec `Plans/SPEC — PL DEV LIVE SKY GROUND (S361).md`, his "Build both phase 1s" then "Phase 2s now" 12-04): the
/// sun and moon where he stands, computed on the phone (no network, no key), and the tint the sun puts over Home's ground.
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

    public struct Tint: Equatable, Sendable { public let r, g, b, a: Double }

    /// The ramp's stops by sun altitude: ink at night, deep blue at nautical dusk, rose at the horizon, gold in the golden
    /// hour, pale sky by day. The opacity stays low so the ground's curves and every text on Home keep their contrast.
    public static let stops: [(alt: Double, tint: Tint)] = [
        (-18, Tint(r: 0.03, g: 0.04, b: 0.10, a: 0.55)),
        (-10, Tint(r: 0.08, g: 0.12, b: 0.30, a: 0.45)),
        (-3, Tint(r: 0.55, g: 0.30, b: 0.35, a: 0.35)),
        (3, Tint(r: 0.85, g: 0.62, b: 0.25, a: 0.35)),
        (12, Tint(r: 0.70, g: 0.70, b: 0.65, a: 0.22)),
        (30, Tint(r: 0.50, g: 0.68, b: 0.88, a: 0.18)),
    ]

    public static func tint(altitude: Double) -> Tint {
        guard let first = stops.first, let last = stops.last else { return Tint(r: 0, g: 0, b: 0, a: 0) }
        if altitude <= first.alt { return first.tint }
        if altitude >= last.alt { return last.tint }
        for (lo, hi) in zip(stops, stops.dropFirst()) where altitude <= hi.alt {
            let f = (altitude - lo.alt) / (hi.alt - lo.alt)
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
            return Tint(r: mix(lo.tint.r, hi.tint.r), g: mix(lo.tint.g, hi.tint.g), b: mix(lo.tint.b, hi.tint.b), a: mix(lo.tint.a, hi.tint.a))
        }
        return last.tint
    }

    /// A star field that is the same all of one night and new the next: unit-square positions and sizes from the night's date.
    public static func stars(seed: Int, count: Int = 90) -> [(x: Double, y: Double, size: Double)] {
        var s = UInt64(truncatingIfNeeded: seed) &* 6364136223846793005 &+ 1442695040888963407
        func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
        return (0..<count).map { _ in (next(), next() * 0.75, 0.6 + next() * 1.8) }   // the top three quarters: the sky, not the dock
    }
}
