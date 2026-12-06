import Foundation
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit

/// Drop day (his StandBy pick, S365): the countdown to a Friday drop on the Lock Screen and in StandBy.
/// Started from The drop widget's countdown (or Shortcuts); the app ends it once the week is live (RefSetFeed).
struct DropDayAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var live: Bool }
    var week: Int
    var at: Date
    var products: [String]
}

struct FollowDropIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Follow the Next Drop"
    static let description: IntentDescription? = "Counts down to the next Friday drop on the Lock Screen and in StandBy."
    init() {}
    func perform() async throws -> some IntentResult {
        guard let m = SharedState.readRefMoney(), let at = m.dropAt, at > .now, let week = m.dropWeek,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              !Activity<DropDayAttributes>.activities.contains(where: { $0.attributes.week == week }) else { return .result() }
        // A Live Activity runs about 8 hours (Apple HIG); tapped earlier, it is booked to start 8 hours before the drop (ActivityKit, iOS 26).
        let attrs = DropDayAttributes(week: week, at: at, products: m.dropProducts)
        let content = ActivityContent(state: DropDayAttributes.ContentState(live: false), staleDate: at.addingTimeInterval(3600), relevanceScore: 90)
        let start = at.addingTimeInterval(-8 * 3600)
        if start > .now { _ = try? Activity.request(attributes: attrs, content: content, pushType: nil, style: .standard, alertConfiguration: AlertConfiguration(title: "Drop day", body: "The drop opens in 8 hours.", sound: .default), start: start) }
        else { _ = try? Activity.request(attributes: attrs, content: content) }
        return .result()
    }
}

/// The StandBy and Lock Screen face. The countdown runs on the system clock, so it moves without the app.
struct RefDropDayTile: View {
    let week: Int
    let at: Date
    let products: [String]
    let live: Bool
    var pictures: [Image]? = nil

    var body: some View {
        let t = RefSet.time(at)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                RefSet.label("Drop day · Week \(week)")
                Spacer()
                RefSet.label(live ? "Live now" : "\(t.0) \(t.1) PT")
            }
            if live {
                Text("On the shop now").font(RefSet.jost(34, 600)).foregroundStyle(RefSet.gold)
            } else {
                Text(timerInterval: Date.now...max(at, Date.now), countsDown: true)
                    .font(RefSet.jost(34, 600)).monospacedDigit().foregroundStyle(RefSet.text)
            }
            RefDropPictures(count: products.count, height: 40, images: pictures, perRow: 6)   // the pieces (his pick S365)
        }
        .padding(14)   // Apple's Lock Screen margin for Live Activities (HIG)
    }
}
#endif
