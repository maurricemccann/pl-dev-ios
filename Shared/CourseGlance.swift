import Foundation
import SwiftUI
import WidgetKit

/// Continue reading (his pick 12-06, the delivery sheet's book tile): where he is in the Practice course.
/// Written by the app when the Path loads or a lesson finishes. Titles and counts only.
struct CourseGlance: Codable, Equatable, Sendable {
    var unit: Int
    var unitTitle: String
    var next: String        // the next page to read, or the next lesson
    var reading: Bool       // true: a guidebook page; false: a lesson
    var done: Int           // pages read + lessons played
    var total: Int
    var updatedAt: Date
}

extension PLDevKinds {
    static let refReading = "com.psychedluxuries.dev.ref.reading"
}

extension SharedState {
    static func writeCourse(_ g: CourseGlance) {
        guard let id = groupID, let store = UserDefaults(suiteName: id), let data = try? JSONEncoder().encode(g) else { return }
        var before = readCourse()
        before?.updatedAt = g.updatedAt
        store.set(data, forKey: "course")
        if before != g { WidgetCenter.shared.reloadTimelines(ofKind: PLDevKinds.refReading) }
    }

    static func readCourse() -> CourseGlance? {
        guard let id = groupID, let data = UserDefaults(suiteName: id)?.data(forKey: "course") else { return nil }
        return try? JSONDecoder().decode(CourseGlance.self, from: data)
    }
}

/// Small: the sheet's "Continue reading". Medium: the unit's mark beside it.
struct RefReadingTile: View {
    let g: CourseGlance?
    var wide = false

    var body: some View {
        let share = (g?.total ?? 0) > 0 ? Double(g!.done) / Double(g!.total) : 0
        let words = VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                if !wide { RefSet.chip("Unit \(g?.unit ?? 1)") }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(g?.done ?? 0)").font(RefSet.jost(wide ? 34 : 28, 500)).foregroundStyle(RefSet.text)
                    Text("/ \(g?.total ?? 0)").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
                }
            }
            Spacer(minLength: 4)
            Text(g == nil ? "Open the Path once" : g!.reading ? "Continue reading" : "Continue the lesson")
                .font(RefSet.jost(15, 500)).foregroundStyle(RefSet.text).lineLimit(1).minimumScaleFactor(0.85)
            Text(g?.next ?? "The course loads in PL DEV").font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(1)
            HStack(spacing: 8) {
                Text((share * 100).formatted(.number.precision(.fractionLength(0))) + "%").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(RefSet.seat)
                        Capsule().fill(RefSet.gold).frame(width: max(4, geo.size.width * share))
                    }
                }
                .frame(height: 4)
            }
            .padding(.top, 6)
        }
        if wide {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {   // the book's cover, in the house: the unit and its title
                    RefSet.label("Unit \(g?.unit ?? 1)")
                    Text(g?.unitTitle ?? "The Path").font(RefSet.jost(19, 600)).foregroundStyle(RefSet.ground).lineLimit(3).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "book.closed.fill").font(.system(size: 17)).foregroundStyle(RefSet.ground.opacity(0.6))
                }
                .padding(12)
                .frame(width: 104).frame(maxHeight: .infinity, alignment: .topLeading)
                .background(RefSet.gold, in: ContainerRelativeShape())
                words
            }
            .padding(RefSet.pad)
        } else {
            words.padding(RefSet.pad)
        }
    }
}
