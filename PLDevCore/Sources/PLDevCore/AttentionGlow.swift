import Foundation

/// How brightly each home tile shows, from where his attention has gone (S360·b7f2, his 12-01: "I want my most used apps to be
/// brighter than the ones I don't use as often so I can see where my attention goes"). Each open adds 1 to that app's score;
/// scores fade by `decay` a day, so the glow follows recent attention. Spec: vault Plans/SPEC - APPS GLOW WITH ATTENTION (S360).
public enum AttentionGlow {
    public struct Score: Codable, Equatable { public var value: Double; public var at: Date
        public init(value: Double, at: Date) { self.value = value; self.at = at } }

    /// Per day: 0.97 halves a score in about 23 days.
    public static let decay = 0.97
    /// The least-used tile's brightness; the most-used is 1.
    public static let floor = 0.55

    /// A score brought forward to `now`.
    public static func current(_ s: Score, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(s.at) / 86400)
        return s.value * pow(decay, days)
    }

    /// The scores after one open of `id`.
    public static func record(_ id: String, in scores: [String: Score], now: Date = Date()) -> [String: Score] {
        var out = scores
        out[id] = Score(value: (scores[id].map { current($0, now: now) } ?? 0) + 1, at: now)
        return out
    }

    /// Brightness for each id in `ids`, by share of attention: most used 1, least used `floor`, square root between so one
    /// heavy app does not drown the rest (rank was wrong: 17 unused apps tied at rank 4 would all sit near full brightness).
    /// No history at all (or every score equal) leaves every tile at 1.
    public static func brightness(for ids: [String], scores: [String: Score], now: Date = Date()) -> [String: Double] {
        let vals = Dictionary(uniqueKeysWithValues: ids.map { ($0, scores[$0].map { current($0, now: now) } ?? 0) })
        guard let hi = vals.values.max(), let lo = vals.values.min(), hi > lo else {
            return Dictionary(uniqueKeysWithValues: ids.map { ($0, 1.0) })
        }
        return vals.mapValues { floor + (1 - floor) * ((($0 - lo) / (hi - lo))).squareRoot() }
    }
}
