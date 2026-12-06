import SwiftUI
import WidgetKit

struct PickEntry: TimelineEntry { let date: Date; let glance: PickGlance? }

struct PickProvider: TimelineProvider {
    func placeholder(in context: Context) -> PickEntry {
        PickEntry(date: .now, glance: PickGlance(leader: "ember", leaderVotes: 7, total: 19, ground: "#0e0c08", key: "#c9a84c", accent: "#d9702a", text: "#efe6d2", mine: nil, updatedAt: .now))
    }
    func getSnapshot(in context: Context, completion: @escaping (PickEntry) -> Void) { completion(PickEntry(date: .now, glance: SharedState.readPick() ?? placeholder(in: context).glance)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PickEntry>) -> Void) {
        completion(Timeline(entries: [PickEntry(date: .now, glance: SharedState.readPick())], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct PickWidgetView: View {
    let entry: PickEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if let g = entry.glance, let leader = g.leader {
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) { Image(systemName: "paintpalette"); Text("\(g.leaderVotes)").font(.headline) }.widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Colourway").font(.headline).widgetAccentable()
                    Text("\(leader) leads, \(g.leaderVotes) of \(g.total)").lineLimit(1)
                    if let m = g.mine { Text("You picked \(m)").font(.caption2).lineLimit(1) }
                }
            default:
                RefGlances.pick(g, wide: family != .systemSmall)   // restyled in the house set (S365)
            }
        } else {
            RefGlances.pick(nil, wide: false)
        }
    }
}

struct PickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.pickWidget, provider: PickProvider()) { e in
            PickWidgetView(entry: e).widgetURL(URL(string: "pldev://section/pick/results")).containerBackground(RefSet.ground, for: .widget)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("Colourway vote")
        .description("Which colourway leads the vote for the next piece.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}
