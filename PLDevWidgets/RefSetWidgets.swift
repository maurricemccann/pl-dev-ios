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
        .description("See a piece from your archive, a new one each hour, with the day of your streak.")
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
        .description("See this month's calendar, the days you marked in gold.")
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
        .description("Approve or deny the draft on top of the queue, with its picture.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemLarge, .systemMedium])
    }
}

/// The tall Home Screen size, new in iOS 27 (WidgetFamily.systemExtraLargePortrait, Apple docs read S365); none on iOS 26.
let refTall: [WidgetFamily] = { if #available(iOS 27, *) { return [.systemExtraLargePortrait] }; return [] }()
func refIsTall(_ f: WidgetFamily) -> Bool { if #available(iOS 27, *) { return f == .systemExtraLargePortrait }; return false }

struct RefWaitingView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemSmall { RefWaitingSmallTile(g: SharedState.readCapture()) }   // the sheet's Gates Open (12-06)
        else { RefWaitingTile(g: SharedState.readCapture(), tall: refIsTall(family), apple: SharedState.readApple(), house: SharedState.readHouse()) }
    }
}

struct RefDropView: View {
    @Environment(\.widgetFamily) private var family
    let now: Date
    var body: some View { RefDropTile(g: SharedState.readRefMoney(), tall: refIsTall(family), medium: family == .systemMedium, now: now) }   // medium: the sheet's route card (12-06)
}

struct RefTasksView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View { RefTasksTile(g: SharedState.readHouse(), limit: refIsTall(family) ? 8 : 3) }
}

struct RefWaitingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refWaiting, provider: RefProvider()) { _ in
            RefWaitingView().refFrame("pldev://section/house")
        }
        .configurationDisplayName("Waiting on you")
        .description("Everything that needs your word across the house, each row one tap from it.")
        .contentMarginsDisabled()   // the tile keeps its own 16 pt (HIG standard margin)
        .supportedFamilies([.systemSmall, .systemLarge] + refTall)
    }
}

struct RefDropWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refDrop, provider: RefProvider()) { e in
            RefDropView(now: e.date).refFrame("pldev://section/shop")
        }
        .configurationDisplayName("The drop")
        .description("See the next Friday drop: its pieces, the week, and how long until it opens.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemMedium, .systemLarge] + refTall)
    }
}

struct RefPaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refPace, provider: RefProvider()) { _ in
            RefPaceView().refFrame("pldev://home")
        }
        .configurationDisplayName("Year pace")
        .description("Paid this year, the pace it sets, and how far toward the line.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemLarge])
    }
}

struct RefPaceView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemSmall { RefPaceSmallTile(g: SharedState.readRefMoney()) }   // the sheet's Price Alert (12-06)
        else { RefPaceTile(g: SharedState.readRefMoney()) }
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
    var body: some View { RefCurateTile(g: SharedState.readApple(), lib: SharedState.readLibrary(), large: family != .systemMedium, tall: refIsTall(family)) }
}

struct RefCurateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refCurate, provider: RefProvider()) { _ in
            RefCurateView().refFrame("pldev://section/curate")
        }
        .configurationDisplayName("Curate")
        .description("Keep or cut the next piece waiting for your mark.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemLarge, .systemMedium] + refTall)
    }
}

struct RefTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refTasks, provider: RefProvider()) { _ in
            RefTasksView().refFrame("pldev://section/house/founder")
        }
        .configurationDisplayName("Today's tasks")
        .description("Tick off the next tasks on your shift.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemMedium] + refTall)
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
        RefReadingWidget()
        BuddyWidget()
    }
}

/// Continue reading (his pick 12-06, the delivery sheet's book tile): the Practice course, next page or lesson, how far.
struct RefReadingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refReading, provider: RefProvider()) { _ in
            RefReadingView().refFrame("pldev://section/practice/path")
        }
        .configurationDisplayName("Continue reading")
        .description("Pick up the course where you left it: the next page or lesson, and how far you are.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RefReadingView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View { RefReadingTile(g: SharedState.readCourse(), wide: family == .systemMedium) }
}

// MARK: - Buddy (his ask 12-06: "Buddy as a regular animated face"; StandBy ruled out by his word)

struct BuddyEntry: TimelineEntry { let date: Date; let mood: BuddyMood; let frame: Int; let owed: Int }

/// An entry a minute for the hour: each steps Buddy one frame through his mood (forward then back), so he moves while you look.
/// Entries are free; the one reload an hour picks up the house's new state.
struct BuddyProvider: TimelineProvider {
    func placeholder(in context: Context) -> BuddyEntry { BuddyEntry(date: .now, mood: .calm, frame: 0, owed: 0) }
    func getSnapshot(in context: Context, completion: @escaping (BuddyEntry) -> Void) { completion(entries(from: .now, count: 1)[0]) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BuddyEntry>) -> Void) {
        completion(Timeline(entries: entries(from: .now, count: 60), policy: .atEnd))
    }
    private func entries(from start: Date, count: Int) -> [BuddyEntry] {
        let owed = SharedState.readBoardYours() ?? 0   // his open-list rows, not the post queue (his pick 12-06)
        let drew = (SharedState.readPaint()?.today ?? 0) > 0
        let poke = SharedState.readPoke()
        let ping = [0, 1, 2, 3, 4, 5, 4, 3, 2, 1]
        return (0..<count).map { i in
            let d = start.addingTimeInterval(Double(i) * 60)
            return BuddyEntry(date: d, mood: BuddyMood.now(at: d, owed: owed, drewToday: drew, poke: poke), frame: ping[i % ping.count], owed: owed)
        }
    }
}

struct BuddyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.psychedluxuries.dev.ref.buddy", provider: BuddyProvider()) { e in
            BuddyView(e: e).refFrame(e.mood == .thinking ? "pldev://section/house/approvals" : e.mood == .starstruck ? "pldev://section/paint" : "pldev://home")
        }
        .configurationDisplayName("Buddy")
        .description("Buddy keeps you company: his mood follows the house, and a tap gets a reaction.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BuddyView: View {
    @Environment(\.widgetFamily) private var family
    let e: BuddyEntry
    var body: some View {
        BuddyTile(mood: e.mood, frame: e.frame, detail: e.owed > 0 ? "\(e.owed) waiting on you. Tap the tile to see them." : "Nothing waits on you.", wide: family == .systemMedium)
    }
}
