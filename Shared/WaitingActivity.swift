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
    }
}
#endif
