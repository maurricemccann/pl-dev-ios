import SwiftUI
import WidgetKit

// The reference set (S365): each widget wraps its tile from Shared/RefSetTiles.swift, so what ships is what the compare
// loop measured. The app reloads these kinds when the Paint, Apple and Capture numbers change (SharedState writers).

extension PLDevKinds {
    static let refPiece = "com.psychedluxuries.dev.ref.piece"
    static let refMonth = "com.psychedluxuries.dev.ref.month"
    static let refApprove = "com.psychedluxuries.dev.ref.approve"
    static let refWaiting = "com.psychedluxuries.dev.ref.waiting"
    static let refDrop = "com.psychedluxuries.dev.ref.drop"
    static let refPace = "com.psychedluxuries.dev.ref.pace"
    static let refCurate = "com.psychedluxuries.dev.ref.curate"
    static let refTasks = "com.psychedluxuries.dev.ref.tasks"
}

struct RefEntry: TimelineEntry { let date: Date }

/// Your piece changes on the hour (his pick S365, "Random archive piece"): six entries, one per coming hour.
struct RefHourlyProvider: TimelineProvider {
    func placeholder(in context: Context) -> RefEntry { RefEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (RefEntry) -> Void) { completion(RefEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RefEntry>) -> Void) {
        let cal = Calendar.current, hour = cal.dateInterval(of: .hour, for: .now)?.start ?? .now
        let entries = (0..<6).map { RefEntry(date: $0 == 0 ? .now : hour.addingTimeInterval(Double($0) * 3600)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct RefProvider: TimelineProvider {
    func placeholder(in context: Context) -> RefEntry { RefEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (RefEntry) -> Void) { completion(RefEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RefEntry>) -> Void) {
        completion(Timeline(entries: [RefEntry(date: .now)], policy: .after(.now.addingTimeInterval(1800))))
    }
}

private extension View {
    func refFrame(_ link: String) -> some View {
        self.widgetURL(URL(string: link)).containerBackground(for: .widget) { RefSet.backdrop }
    }
}

struct RefPieceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refPiece, provider: RefHourlyProvider()) { e in
            RefPieceTile(g: SharedState.readPaint(), slot: Calendar.current.component(.hour, from: e.date)).refFrame("pldev://section/library")
        }
        .configurationDisplayName("Your piece")
        .description("A piece from your archive, a new one each hour, and the day of your streak.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemSmall])
    }
}

struct RefMonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refMonth, provider: RefProvider()) { _ in
            RefMonthView().refFrame("pldev://section/paint")
        }
        .configurationDisplayName("This month")
        .description("Every day this month, the marked ones in gold, today brightest.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}

struct RefApproveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refApprove, provider: RefProvider()) { _ in
            RefApproveView().refFrame("pldev://section/house/approvals")
        }
        .configurationDisplayName("Approve or deny")
        .description("The draft on top of the queue, its picture, with Approve and Deny.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemLarge, .systemMedium])
    }
}

struct RefWaitingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refWaiting, provider: RefProvider()) { _ in
            RefWaitingTile(g: SharedState.readCapture()).refFrame("pldev://section/house")
        }
        .configurationDisplayName("Waiting on you")
        .description("Everything that needs your word across the house, each row one tap from it.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemLarge])
    }
}

struct RefDropWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refDrop, provider: RefProvider()) { e in
            RefDropTile(g: SharedState.readRefMoney(), now: e.date).refFrame("pldev://section/shop")
        }
        .configurationDisplayName("The drop")
        .description("The next Friday drop: when, which week, how long until it opens.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemMedium])
    }
}

struct RefPaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refPace, provider: RefProvider()) { _ in
            RefPaceTile(g: SharedState.readRefMoney()).refFrame("pldev://home")
        }
        .configurationDisplayName("Year pace")
        .description("Paid this year, the pace it sets, and how far toward the line.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemLarge])
    }
}

/// Two sizes from one widget: the family picks the tile (his "every widget in 2 sizes", S365).
struct RefMonthView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemSmall { RefMonthTile(g: SharedState.readPaint()) } else { RefMonthWideTile(g: SharedState.readPaint()) }
    }
}

struct RefApproveView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemLarge { RefApproveLargeTile(g: SharedState.readApple()) } else { RefApproveTile(g: SharedState.readApple()) }
    }
}

struct RefCurateView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View { RefCurateTile(g: SharedState.readApple(), lib: SharedState.readLibrary(), large: family == .systemLarge) }
}

struct RefCurateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refCurate, provider: RefProvider()) { _ in
            RefCurateView().refFrame("pldev://section/curate")
        }
        .configurationDisplayName("Curate")
        .description("The next piece waiting for your mark, with Keep and Cut.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemLarge, .systemMedium])
    }
}

struct RefTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refTasks, provider: RefProvider()) { _ in
            RefTasksTile(g: SharedState.readHouse()).refFrame("pldev://section/house/founder")
        }
        .configurationDisplayName("Today's tasks")
        .description("The next tasks on your shift; tick one from here.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemMedium])
    }
}

/// The third group (a bundle's builder takes ten at a time).
struct PLDevRefSetWidgets: WidgetBundle {
    var body: some Widget {
        RefPieceWidget()
        RefMonthWidget()
        RefApproveWidget()
        RefWaitingWidget()
        RefDropWidget()
        RefPaceWidget()
        RefCurateWidget()
        RefTasksWidget()
    }
}
