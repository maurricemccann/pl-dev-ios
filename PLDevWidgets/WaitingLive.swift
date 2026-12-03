import ActivityKit
import SwiftUI
import WidgetKit

/// The Lock Screen and Dynamic Island face of WaitingAttributes: how many things wait for his tap, and the first one.
struct WaitingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WaitingAttributes.self) { ctx in
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(HouseTint.key)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.state.count == 1 ? "1 thing waits for you" : "\(ctx.state.count) things wait for you").font(.headline.weight(.semibold))
                    Text(ctx.state.first).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Text(ctx.isStale ? "Open PL DEV to refresh" : "Tap to approve or deny").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.35))
            .activitySystemActionForegroundColor(HouseTint.key)
            .widgetURL(URL(string: "pldev://section/mind"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(ctx.state.count)", systemImage: "hand.raised.fill").font(.headline.weight(.semibold)).foregroundStyle(HouseTint.key)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(ctx.state.first).font(.subheadline).lineLimit(2)
                }
            } compactLeading: {
                Image(systemName: "hand.raised.fill").foregroundStyle(HouseTint.key)
            } compactTrailing: {
                Text("\(ctx.state.count)").font(.caption.weight(.semibold)).monospacedDigit()
            } minimal: {
                Text("\(ctx.state.count)").font(.caption.weight(.bold)).foregroundStyle(HouseTint.key)
            }
            .widgetURL(URL(string: "pldev://section/mind"))
        }
    }
}
