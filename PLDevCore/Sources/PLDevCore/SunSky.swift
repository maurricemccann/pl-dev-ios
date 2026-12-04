import Foundation

/// Live sky, phase 1 (spec `Plans/SPEC — PL DEV LIVE SKY GROUND (S361).md`, his "Build both phase 1s" 12-04): the sun's
/// altitude where he stands, computed on the phone (no network, no key), and the tint it puts over Home's ground.
public enum SunSky {
    /// Sun altitude in degrees above the horizon (low-precision solar position, good to about half a degree).
    public static func altitude(lat: Double, lon: Double, at date: Date) -> Double {
        let rad = Double.pi / 180
        let d = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545   // days since J2000
        let g = (357.528 + 0.9856003 * d) * rad
        let lambda = (280.460 + 0.9856474 * d + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let eps = (23.439 - 0.0000004 * d) * rad
        let ra = atan2(cos(eps) * sin(lambda), cos(lambda))
        let dec = asin(sin(eps) * sin(lambda))
        let gmst = (280.46061837 + 360.98564736629 * d) * rad
        let ha = gmst + lon * rad - ra
        return asin(sin(lat * rad) * sin(dec) + cos(lat * rad) * cos(dec) * cos(ha)) / rad
    }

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
}
