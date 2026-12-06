import AppIntents
import SwiftUI
import WidgetKit

// The apple lane's widget: buttons that act (Button(intent:)). Small and medium on the Home Screen and in StandBy (a small
// widget is what StandBy shows), plus Lock Screen rectangular, circular and inline. A tap writes to the queue; the app sends it.

struct AppleEntry: TimelineEntry { let date: Date; let glance: AppleGlance? }

struct AppleProvider: TimelineProvider {
    func placeholder(in context: Context) -> AppleEntry {
        AppleEntry(date: .now, glance: AppleGlance(draftCount: 3, draftID: "x", draftPlatform: "instagram", draftCaption: "A draft waits for your word.", habitsLeft: 2))
    }
    func getSnapshot(in context: Context, completion: @escaping (AppleEntry) -> Void) { completion(AppleEntry(date: .now, glance: SharedState.readApple() ?? placeholder(in: context).glance)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<AppleEntry>) -> Void) {
        completion(Timeline(entries: [AppleEntry(date: .now, glance: SharedState.readApple())], policy: .after(.now.addingTimeInterval(1800))))
    }
}

struct AppleWidgetView: View {
    let entry: AppleEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let g = entry.glance ?? AppleGlance()
        switch family {
        case .accessoryInline:
            Text(g.draftCount > 0 ? "\(g.draftCount) drafts waiting" : (g.habitsLeft > 0 ? "\(g.habitsLeft) habits left" : "Nothing waiting"))
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: g.draftCount > 0 ? "tray.full" : "checkmark.circle")
                Text("\(g.draftCount)").font(.headline).monospacedDigit()
            }
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(g.draftCount > 0 ? "\(g.draftCount) drafts waiting" : "No drafts waiting").font(.headline).widgetAccentable()
                if let c = g.draftCaption { Text(c).font(.caption2).lineLimit(2) }
                else if let h = g.habitLabel { Text("Next habit: \(h)").font(.caption2).lineLimit(2) }
                else { Text("Up to date").font(.caption2) }
            }
        case .systemLarge: RefActTile(g: g, size: .large)   // restyled in the house set, and a large one (S365)
        case .systemMedium: RefActTile(g: g, size: .medium)
        default: RefActTile(g: g, size: .small)   // also StandBy: a small widget is what the night clock shows
        }
    }
}

struct AppleActionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.appleWidget, provider: AppleProvider()) { e in
            AppleWidgetView(entry: e).widgetURL(URL(string: "pldev://section/house/approvals")).containerBackground(RefSet.ground, for: .widget)
        }
        .configurationDisplayName("Act from here")
        .description("Approve or hold the draft on top, keep or cut the top Curate card, tick the next habit.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
