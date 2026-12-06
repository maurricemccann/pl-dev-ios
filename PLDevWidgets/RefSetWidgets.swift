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
}

struct RefEntry: TimelineEntry { let date: Date }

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
        StaticConfiguration(kind: PLDevKinds.refPiece, provider: RefProvider()) { _ in
            RefPieceTile(g: SharedState.readPaint()).refFrame("pldev://section/paint")
        }
        .configurationDisplayName("Today's piece")
        .description("Your newest piece, the day of your streak and when you last made a mark.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemSmall])
    }
}

struct RefMonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refMonth, provider: RefProvider()) { _ in
            RefMonthTile(g: SharedState.readPaint()).refFrame("pldev://section/paint")
        }
        .configurationDisplayName("This month")
        .description("Every day this month, the marked ones in gold, today brightest.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemSmall])
    }
}

struct RefApproveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PLDevKinds.refApprove, provider: RefProvider()) { _ in
            RefApproveTile(g: SharedState.readApple()).refFrame("pldev://section/house/approvals")
        }
        .configurationDisplayName("Approve or deny")
        .description("The draft on top of the queue, with Approve and Deny.")
        .contentMarginsDisabled()   // the tile keeps its own 17 pt, measured on the reference
        .supportedFamilies([.systemMedium])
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

/// The third group (a bundle's builder takes ten at a time).
struct PLDevRefSetWidgets: WidgetBundle {
    var body: some Widget {
        RefPieceWidget()
        RefMonthWidget()
        RefApproveWidget()
        RefWaitingWidget()
        RefDropWidget()
        RefPaceWidget()
    }
}
