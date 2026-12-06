import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Practice widget: today's loop and the soft streak, from the app's last read

struct PracticeEntry: TimelineEntry {
    let date: Date
    let glance: PracticeGlance?
}

struct PracticeProvider: TimelineProvider {
    func placeholder(in context: Context) -> PracticeEntry {
        PracticeEntry(date: .now, glance: PracticeGlance(monthDays: 14, totalDays: 62, weekDays: 5, morning: true, evening: false, habitsDone: 2, habitsTotal: 3,
                                                         lessonTitle: "Prepared for Luxury", line: "I am prepared for every opportunity that comes my way now.", updatedAt: .now))
    }
    func getSnapshot(in context: Context, completion: @escaping (PracticeEntry) -> Void) {
        completion(PracticeEntry(date: .now, glance: PracticeGlance.read() ?? placeholder(in: context).glance))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PracticeEntry>) -> Void) {
        // the app reloads this kind when its numbers change; the hourly refresh only keeps "today" honest across midnight
        completion(Timeline(entries: [PracticeEntry(date: .now, glance: PracticeGlance.read())], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct PracticeWidgetView: View {
    let entry: PracticeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let g = entry.glance {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Practice").font(.headline).widgetAccentable()
                    Text("\(g.morning ? "Morning ✓" : "Morning") · \(g.evening ? "Evening ✓" : "Evening")")
                    if g.habitsTotal > 0 { Text("\(g.habitsDone) of \(g.habitsTotal) habits") }
                }
            case .accessoryCircular:
                Gauge(value: Double(done(g)), in: 0...Double(max(total(g), 1))) { Image(systemName: "heart.text.square") } currentValueLabel: { Text("\(done(g))") }
                    .gaugeStyle(.accessoryCircularCapacity)
            default:
                RefGlances.practice(g, wide: family != .systemSmall)   // restyled in the house set (S365)
            }
        } else {
            RefGlances.practice(nil, wide: false)
        }
    }

    /// Today's loop: the two check-ins and the habits.
    private func total(_ g: PracticeGlance) -> Int { 2 + g.habitsTotal }
    private func done(_ g: PracticeGlance) -> Int { (g.morning ? 1 : 0) + (g.evening ? 1 : 0) + g.habitsDone }
}

struct PracticeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.practiceWidget, provider: PracticeProvider()) { entry in
            PracticeWidgetView(entry: entry)
                .widgetURL(URL(string: "pldev://section/practice"))
                .containerBackground(RefSet.ground, for: .widget)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("Practice")
        .description("Today's check-ins and habits, and the days you have practised.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

// MARK: - Buddy in the Dynamic Island

/// His pieces composed small for the island (the widget cannot read the app's resources): rest and his open grin (crowned 11-15),
/// and since S365 ("Buddy: his faces") one still from each of his drawn sequences: think, star, proud, sleepy.
private func buddyFace(_ face: String) -> Image {
    let known = ["open", "rest", "think", "star", "proud", "sleepy"]
    if let u = Bundle.main.url(forResource: "buddy-island-" + (known.contains(face) ? face : "rest"), withExtension: "png"),
       let i = UIImage(contentsOfFile: u.path) { return Image(uiImage: i) }
    return Image(systemName: "face.smiling")
}

struct BuddyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BuddyAttributes.self) { ctx in
            HStack(spacing: 12) {
                buddyFace(ctx.isStale ? "sleepy" : ctx.state.face).resizable().scaledToFit().frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Buddy").font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text)
                    Text(ctx.isStale ? "Open Practice" : ctx.state.line).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(RefSet.ground)
            .widgetURL(URL(string: "pldev://section/practice/path"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { buddyFace(ctx.state.face).resizable().scaledToFit().frame(width: 52, height: 52) }
                DynamicIslandExpandedRegion(.center) { Text(ctx.state.line).font(.headline.weight(.semibold)).lineLimit(2) }
            } compactLeading: {
                buddyFace(ctx.state.face).resizable().scaledToFit().frame(width: 24, height: 24)
            } compactTrailing: {
                EmptyView()
            } minimal: {
                buddyFace(ctx.state.face).resizable().scaledToFit().frame(width: 22, height: 22)
            }
            .widgetURL(URL(string: "pldev://section/practice/path"))
        }
    }
}

// MARK: - The rehearsal as a Live Activity

struct RehearsalLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RehearsalAttributes.self) { ctx in
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "wind").font(.title2).foregroundStyle(RefSet.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.isStale ? "Open Practice" : ctx.state.title).font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text)
                    Text(ctx.attributes.desire).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(timerInterval: ctx.attributes.started...ctx.attributes.ends, countsDown: true).font(RefSet.jost(22, 600)).monospacedDigit().foregroundStyle(RefSet.text).frame(width: 64, alignment: .trailing)
            }
            .padding(16)
            .activityBackgroundTint(RefSet.ground)
            .smallFamilyFit()
            .activitySystemActionForegroundColor(RefSet.gold)
            .widgetURL(URL(string: "pldev://section/practice/rehearsal"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("\(ctx.state.stage + 1) of 5", systemImage: "wind").font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text).foregroundStyle(RefSet.gold) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: ctx.attributes.started...ctx.attributes.ends, countsDown: true).font(RefSet.jost(17, 600)).monospacedDigit().frame(width: 60, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ctx.state.title).font(RefSet.jost(17, 600)).foregroundStyle(RefSet.text)
                        ProgressView(value: Double(ctx.state.stage + 1), total: 5).tint(RefSet.gold)
                    }
                }
            } compactLeading: {
                Image(systemName: "wind").foregroundStyle(RefSet.gold)
            } compactTrailing: {
                Text(timerInterval: ctx.attributes.started...ctx.attributes.ends, countsDown: true).font(.caption.monospacedDigit()).frame(width: 40).lineLimit(1).minimumScaleFactor(0.6)   // iOS 27: the island in landscape cannot grow wider
            } minimal: {
                Image(systemName: "wind").foregroundStyle(RefSet.gold)
            }
            .widgetURL(URL(string: "pldev://section/practice/rehearsal"))
        }
        .supplementalActivityFamilies([.small, .medium])   // iOS 27 forwards it to the Watch Smart Stack and CarPlay
    }
}
