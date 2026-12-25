import Foundation

/// The thrown dream (his words 12-25: "Make the dream orb a throwable object and he can throw it to either unlock stuff or get things out of the way like the
/// people blocking him"). Plain rules, no engine types, so they are tested on Linux in CI: what a throw is aimed at and what a flying dream touches.
public enum PLWThrow {
    public static let range: Float = 18, speed: Float = 20, homeSpeed: Float = 26, orbRadius: Float = 0.28
    /// How far off the middle of the view a thing may be and still be helped by the aim (the cosine of 28 degrees; thumbs are not mice).
    public static let cone: Float = 0.883

    static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }

    /// The things a throw from `hand` along `look` could be meant for, best first: near the middle of the view counts most, then nearer. `look` has length 1.
    public static func rank(from hand: SIMD3<Float>, look: SIMD3<Float>, things: [SIMD3<Float>]) -> [Int] {
        things.indices.compactMap { i -> (Int, Float)? in
            let d = things[i] - hand, l = dot(d, d).squareRoot()
            guard l > 0.2, l <= range else { return nil }
            let c = dot(d, look) / l
            // a thing right beside him is hard to centre in the view, so the cone widens as it comes close
            guard c >= (l < 3 ? 0.5 : cone) else { return nil }
            return (i, (1 - c) * 40 + l * 0.25)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// True when the dream, moving from `a` to `b` in one frame, touches a ball of `radius` at `centre`.
    public static func touches(from a: SIMD3<Float>, to b: SIMD3<Float>, centre: SIMD3<Float>, radius: Float) -> Bool {
        let ab = b - a, l2 = dot(ab, ab)
        let t = l2 > 1e-9 ? min(1, max(0, dot(centre - a, ab) / l2)) : 0
        let d = centre - (a + ab * t), r = radius + orbRadius
        return dot(d, d) <= r * r
    }
}
