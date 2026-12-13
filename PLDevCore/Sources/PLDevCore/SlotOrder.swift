import Foundation

/// Do-it slots, phase 3 (spec: vault Plans/SPEC - PL DEV DO-IT SLOTS (S367)): a task passed over in 2 slots moves up one place.
public enum SlotOrder {
    /// `ids` in their priority order; `passes` = how many slots each task was handed and left undone.
    /// Every 2 passes lift a task one place. Ties keep the original order.
    public static func aged(_ ids: [String], passes: [String: Int]) -> [String] {
        // a lifted task takes the place of the one above it, so it ranks half a step ahead of that place
        func rank(_ at: Int, _ id: String) -> Double {
            let lift = (passes[id] ?? 0) / 2
            return lift == 0 ? Double(at) : Double(at - lift) - 0.5
        }
        return ids.enumerated()
            .sorted { rank($0.offset, $0.element) != rank($1.offset, $1.element) ? rank($0.offset, $0.element) < rank($1.offset, $1.element) : $0.offset < $1.offset }
            .map(\.element)
    }

    /// How many slots each task was handed and left: fired entries (`at` <= now) newer than `window` seconds whose task is still waiting.
    public static func passes(log: [(id: String, at: Double)], now: Double, waiting: Set<String>, window: Double = 3 * 86_400) -> [String: Int] {
        var out: [String: Int] = [:]
        for e in log where e.at <= now && e.at > now - window && waiting.contains(e.id) { out[e.id, default: 0] += 1 }
        return out
    }
}
