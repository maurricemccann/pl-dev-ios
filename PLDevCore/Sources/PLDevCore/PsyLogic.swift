import Foundation

// Psyclaupse's plain logic, the same rules as the PC app (jarvis-os native/src/hud.rs and talk.rs): what mood it is in, what it says
// it is doing, which words to read aloud, and keys never leaving the phone. No network and no screen here, so CI can test it.

/// What the face shows. Waiting on you is its own state, so a question never hides as "thinking".
public enum PsyMood: String, Sendable, CaseIterable {
    case idle, listen, think, ask, speak, done, error, down
    public var word: String {
        switch self {
        case .idle: "ready"
        case .listen: "listening"
        case .think: "thinking"
        case .ask: "waiting on you"
        case .speak: "speaking"
        case .done: "done"
        case .error: "something failed"
        case .down: "not connected"
        }
    }
}

/// One line of the call (PL Call's session events).
public struct PsyEvent: Sendable, Equatable, Identifiable {
    public let seq: Int
    public let role: String
    public let text: String
    public let turnEnd: Bool
    public let ask: String?        // the request id of a question or a permission that blocks
    public let answered: String?   // the request id this line answers
    public var id: Int { seq }
    public var isMessage: Bool { !text.isEmpty && ["assistant", "user", "phone"].contains(role) }

    /// The events of `rc/api/sessions/call/events`. A line without a sequence number is left out: it could not be placed.
    public static func parse(_ data: Data) -> [PsyEvent]? {
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let rows = j["events"] as? [[String: Any]] else { return nil }
        return rows.compactMap { e in
            guard let seq = (e["sequenceNum"] as? Int) ?? (e["sequenceNum"] as? String).flatMap({ Int($0) }) else { return nil }
            let type = e["type"] as? String, rid = e["requestId"] as? String
            let blocks = e["permissionRequest"] != nil && e["isBlockingControl"] as? Bool == true
            let shown = type == nil || type == "message"
            return PsyEvent(seq: seq, role: e["role"] as? String ?? "",
                            text: shown ? (e["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : "",
                            turnEnd: e["isTurnEnd"] as? Bool == true || type == "result",
                            ask: blocks ? rid : nil, answered: type == "permission_answered" ? rid : nil)
        }
    }
}

public enum PsyLogic {
    /// Questions and permissions nobody has answered yet.
    public static func openAsks(_ events: [PsyEvent]) -> Int {
        let answered = Set(events.compactMap(\.answered))
        return Set(events.compactMap(\.ask)).subtracting(answered).count
    }

    /// Claude's lines after `seq`: what to read aloud and what NOW shows.
    public static func replies(_ events: [PsyEvent], after seq: Int) -> [PsyEvent] {
        events.filter { $0.seq > seq && $0.role == "assistant" && !$0.text.isEmpty }
    }

    /// The turn he started at `seq` is over.
    public static func turnEnded(_ events: [PsyEvent], after seq: Int) -> Bool { events.contains { $0.seq > seq && $0.turnEnd } }

    /// The mood from what is real, most urgent first (the order of the PC app).
    public static func mood(connected: Bool, asks: Int, listening: Bool, speaking: Bool, waiting: Bool, failed: Bool, justDone: Bool) -> PsyMood {
        if !connected { return .down }
        if listening { return .listen }
        if asks > 0 { return .ask }
        if speaking { return .speak }
        if failed { return .error }
        if waiting { return .think }
        return justDone ? .done : .idle
    }

    /// The one line a dangerous approval shows first: it deletes, it spends, or it cannot be undone. Nil for an ordinary approval.
    /// The same word lists as the PC app (jarvis-os native/src/hands.rs consequence), so both ask for the 2 second hold on the same asks.
    public static func consequence(_ desc: String, _ text: String = "") -> String? {
        let lower = (desc + " " + text).lowercased()
        let words = Set(lower.split { !($0.isLetter || $0.isNumber) }.map(String.init))
        func has(_ list: [String]) -> Bool { !words.isDisjoint(with: list) }
        let kind: String
        if has(["delete", "deletes", "deleted", "remove", "removes", "erase", "erases", "wipe", "wipes", "purge", "overwrite", "rm", "del", "rmdir"]) {
            kind = "Deletes"
        } else if has(["spend", "spends", "pay", "pays", "charge", "charges", "buy", "buys", "purchase", "refund", "refunds"]) || lower.contains("$") {
            kind = "Spends money"
        } else if has(["irreversible", "permanent", "permanently", "force"]) || lower.contains("cannot be undone") || lower.contains("can't be undone") {
            kind = "Cannot be undone"
        } else {
            return nil
        }
        return "\(kind): \(desc.prefix(120))"
    }

    /// The text with anything that looks like a key taken out, and how many were. Commit hashes and ids stay.
    public static func scrub(_ s: String) -> (text: String, removed: Int) {
        var out = "", word = "", n = 0
        func flush() {
            if isSecret(word) { out += "[secret removed]"; n += 1 } else { out += word }
            word = ""
        }
        for c in s {
            if c.isASCII && (c.isLetter || c.isNumber || c == "_" || c == "-") { word.append(c) } else { flush(); out.append(c) }
        }
        flush()
        return (out, n)
    }

    static func isSecret(_ t: String) -> Bool {
        let prefixes = ["sk-", "AKIA", "AIza"]   // GitHub and Slack tokens are 32 or longer: the rule below takes them
        if t.count >= 16 && prefixes.contains(where: t.hasPrefix) { return true }
        let hexOrID = t.count <= 40 && t.allSatisfy { $0.isHexDigit || $0 == "-" }
        return t.count >= 32 && !hexOrID && t.contains(where: \.isNumber) && t.contains(where: \.isLetter)
    }
}
