import ActivityKit
import SwiftUI
import WidgetKit

/// The Lock Screen and Dynamic Island face of WaitingAttributes: how many things wait for his tap, and the first one.
struct WaitingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WaitingAttributes.self) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(RefSet.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.state.count == 1 ? "1 thing waits for you" : "\(ctx.state.count) things wait for you").font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text)
                        Text(ctx.state.first).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(2)
                        if ctx.isStale { Text("Open PL DEV to refresh").font(RefSet.jost(11)).foregroundStyle(RefSet.muted) }
                    }
                    Spacer(minLength: 0)
                }
                // the first card only, the one named above: a yes covers this one action (stale = no buttons, never answer an old card)
                if !ctx.state.id.isEmpty && !ctx.isStale {
                    HStack(spacing: 10) {
                        Button(intent: AnswerWaitingIntent(id: ctx.state.id, kind: ctx.state.kind, allow: true)) {
                            Label("Approve", systemImage: "checkmark").frame(maxWidth: .infinity)
                        }.tint(RefSet.gold)
                        Button(intent: AnswerWaitingIntent(id: ctx.state.id, kind: ctx.state.kind, allow: false)) {
                            Label(ctx.state.kind == "run" ? "Cancel" : "Deny", systemImage: "xmark").frame(maxWidth: .infinity)
                        }.tint(RefSet.seat)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(16)
            .activityBackgroundTint(RefSet.ground)
            .activitySystemActionForegroundColor(RefSet.gold)
            .widgetURL(URL(string: "pldev://section/mind/board"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(ctx.state.count)", systemImage: "hand.raised.fill").font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text).foregroundStyle(RefSet.gold)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(ctx.state.first).font(RefSet.jost(15)).foregroundStyle(RefSet.text).lineLimit(2)
                }
            } compactLeading: {
                Image(systemName: "hand.raised.fill").foregroundStyle(RefSet.gold)
            } compactTrailing: {
                Text("\(ctx.state.count)").font(.caption.weight(.semibold)).monospacedDigit()
            } minimal: {
                Text("\(ctx.state.count)").font(.caption.weight(.bold)).foregroundStyle(RefSet.gold)
            }
            .widgetURL(URL(string: "pldev://section/mind/board"))
        }
    }
}
