import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - House widget: drafts waiting and the shift, from the app's last read

// The PLOS home widget was removed on his word (S365·38fd widget review); the shift's live activity stays.
struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftAttributes.self) { ctx in
            RefShiftTile(task: ctx.state.task, time: ctx.state.time, done: ctx.state.done, total: ctx.state.total, stale: ctx.isStale)   // the reference set (S365)
            .activityBackgroundTint(RefSet.ground)
            .smallFamilyFit()
            .activitySystemActionForegroundColor(HouseTint.key)
            .widgetURL(URL(string: "pldev://section/house"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(ctx.state.done)/\(ctx.state.total)", systemImage: "checklist").font(.headline.weight(.semibold)).foregroundStyle(HouseTint.key)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let t = ctx.state.time { Text(t).font(.headline.weight(.medium)).monospacedDigit() }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ctx.state.task).font(.headline.weight(.semibold)).lineLimit(2)
                        ProgressView(value: Double(ctx.state.done), total: Double(max(ctx.state.total, 1))).tint(HouseTint.key)
                    }
                }
            } compactLeading: {
                Image(systemName: "checklist").foregroundStyle(HouseTint.key)
            } compactTrailing: {
                Text("\(ctx.state.done)/\(ctx.state.total)").font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)   // iOS 27: the island in landscape cannot grow wider
            } minimal: {
                Text("\(ctx.state.total - ctx.state.done)").font(.caption.weight(.bold)).foregroundStyle(HouseTint.key)
            }
            .widgetURL(URL(string: "pldev://section/house"))
        }
        .supplementalActivityFamilies([.small, .medium])   // iOS 27 forwards it to the Watch Smart Stack and CarPlay
    }
}

/// The Watch Smart Stack and CarPlay show a Live Activity small: the same Lock Screen view, scaled to fit (WWDC26 Live Activities essentials).
struct SmallFamilyFit: ViewModifier {
    @Environment(\.activityFamily) private var family
    func body(content: Content) -> some View {
        if family == .small { content.dynamicTypeSize(.xSmall).minimumScaleFactor(0.6) } else { content }
    }
}
extension View { func smallFamilyFit() -> some View { modifier(SmallFamilyFit()) } }

/// Drop day (his StandBy pick, S365): the countdown to the Friday drop.
struct DropDayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DropDayAttributes.self) { ctx in
            RefDropDayTile(week: ctx.attributes.week, at: ctx.attributes.at, products: ctx.attributes.products, live: ctx.state.live)
                .activityBackgroundTint(RefSet.ground)
                .activitySystemActionForegroundColor(RefSet.gold)
                .widgetURL(URL(string: "pldev://section/shop"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "hanger").foregroundStyle(RefSet.gold) }
                DynamicIslandExpandedRegion(.trailing) { Text("Week \(ctx.attributes.week)").font(RefSet.jost(15, 500)) }
                DynamicIslandExpandedRegion(.bottom) {
                    if ctx.state.live { Text("On the shop now").font(RefSet.jost(17, 600)).foregroundStyle(RefSet.gold) }
                    else { Text(timerInterval: Date.now...max(ctx.attributes.at, Date.now), countsDown: true).font(RefSet.jost(24, 600)).monospacedDigit() }
                }
            } compactLeading: {
                Image(systemName: "hanger").foregroundStyle(RefSet.gold)
            } compactTrailing: {
                if ctx.state.live { Text("Live").font(.caption.weight(.semibold)) }
                else { Text(timerInterval: Date.now...max(ctx.attributes.at, Date.now), countsDown: true).font(.caption.weight(.semibold)).monospacedDigit().frame(maxWidth: 52) }
            } minimal: {   // live information, not a logo (HIG: the Timer shows its time here)
                if ctx.state.live { Image(systemName: "hanger").foregroundStyle(RefSet.gold) }
                else { Text(timerInterval: Date.now...max(ctx.attributes.at, Date.now), countsDown: true, showsHours: false).font(.caption2.weight(.semibold)).monospacedDigit().frame(maxWidth: 40) }
            }
            .widgetURL(URL(string: "pldev://section/shop"))
        }
    }
}
