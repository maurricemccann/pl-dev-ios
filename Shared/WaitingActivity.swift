import AppIntents
import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// What waits for his tap (Control Room cards + Claude's allow/deny cards) on the Lock Screen and in the Dynamic Island
/// (his pick 12-03, from the video research). Started by the app when it sees something waiting, ended when nothing does.
/// Local only: no push on this account, so it starts while PL DEV is open; pl-cron's phone push covers the closed app.
struct WaitingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var count: Int
        var first: String   // the oldest thing waiting, in words
        var id: String = "" // the first item's card id, for the Approve / Deny buttons
        var kind: String = "" // "run" (a Control Room card) or "ask" (Claude's allow/deny card)
    }
}
#endif

/// The app sets this at launch; the intent below runs in the app's own process (LiveActivityIntent) and calls it.
@MainActor enum WaitingBridge {
    static var answer: ((_ id: String, _ kind: String, _ allow: Bool) async -> String?)?
}

/// Approve or Deny from the Lock Screen: one card, the one the Live Activity shows, nothing else.
struct AnswerWaitingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer What Waits"
    static let isDiscoverable = false   // only the Live Activity's buttons start it, never Siri or Shortcuts on their own

    @Parameter(title: "Card") var id: String
    @Parameter(title: "Kind") var kind: String
    @Parameter(title: "Allow") var allow: Bool

    init() {}
    init(id: String, kind: String, allow: Bool) { self.id = id; self.kind = kind; self.allow = allow }

    @MainActor func perform() async throws -> some IntentResult {
        for _ in 0..<20 where WaitingBridge.answer == nil { try? await Task.sleep(for: .milliseconds(100)) }   // a cold start sets the hook late
        guard let answer = WaitingBridge.answer else { throw IntentBridgeError.notReady }
        if let problem = await answer(id, kind, allow) { throw WaitingAnswerError(message: problem) }
        return .result()
    }
}

struct WaitingAnswerError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: message) }
}
