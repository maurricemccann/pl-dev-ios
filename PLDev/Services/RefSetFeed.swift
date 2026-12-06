import Foundation
import ActivityKit
import WidgetKit

/// The reference set's money tiles (S365): the year's paid total, the line it is measured against and the next Friday
/// drop, from pl-cron `api/widget/performance` (the same read as the Performance page). At most once every 30 minutes.
@MainActor enum RefSetFeed {
    private static var last: Date?

    private struct Reply: Decodable {
        struct Line: Decodable { let amount: Double; let label: String }
        struct Money: Decodable { let ytd: Double?; let month: Double?; let orders_ytd: Int?; let lines: [Line]? }
        struct Drop: Decodable { let at: String; let week: Int; let products: [String]; let images: [String]? }
        let money: Money?
        let next_drop: Drop?
    }

    static func refresh(model: AppModel) async {
        if let last, Date().timeIntervalSince(last) < 1800 { return }
        guard let http = model.http,
              let data = try? await http.send(RequestPlan(origin: "cron", path: "api/widget/performance"), timeout: 30),
              let r = try? JSONDecoder().decode(Reply.self, from: data), let m = r.money, let ytd = m.ytd else { return }   // a failed read keeps the last numbers
        last = Date()
        let line = m.lines?.first
        SharedState.writeRefMoney(RefMoneyGlance(ytd: ytd, month: m.month ?? 0, ordersYTD: m.orders_ytd ?? 0,
                                                 lineAmount: line?.amount, lineLabel: line?.label,
                                                 dropAt: r.next_drop.flatMap { ISO8601DateFormatter().date(from: $0.at) },
                                                 dropWeek: r.next_drop?.week, dropProducts: r.next_drop?.products ?? [], updatedAt: .now))
        await saveDropPictures(r.next_drop)
        await pickArchive(model: model)
        await endDropDays()
    }

    /// The next drop's pictures into the app group, once per week (the widgets cannot fetch).
    private static func saveDropPictures(_ d: Reply.Drop?) async {
        guard let d else { return }
        let key = "pldev.ref.dropPicturesWeek.300", have = UserDefaults.standard.integer(forKey: key)
        let missing = (0..<min(6, d.products.count)).contains { i in RefSet.dropURL(i).map { !FileManager.default.fileExists(atPath: $0.path) } ?? true }
        guard have != d.week || missing else { return }
        for (i, u) in (d.images ?? []).prefix(6).enumerated() { await RefImages.save(URL(string: u), to: RefSet.dropURL(i), side: 300) }   // a 94 pt thumbnail
        UserDefaults.standard.set(d.week, forKey: key)
        WidgetCenter.shared.reloadTimelines(ofKind: "com.psychedluxuries.dev.ref.drop")   // the pictures came after the numbers' redraw (12-06)
    }

    /// Your piece (his pick S365, "Random archive piece"): six of his archive works a day, the widget shows a new one each hour.
    private static func pickArchive(model: AppModel) async {
        let key = "pldev.ref.archiveDay.460", today = String(ISO8601DateFormatter().string(from: .now).prefix(10))
        guard UserDefaults.standard.string(forKey: key) != today else { return }
        if LibraryData.shared.items.isEmpty { try? await LibraryData.shared.load(model: model) }
        let works = LibraryData.shared.items.filter { $0.class == "archive-work" }.shuffled().prefix(6)
        guard !works.isEmpty else {   // fail loud (12-06): the card says why, and the next refresh tries again
            RefSet.setNote(RefSet.archiveURL(0), LibraryData.shared.items.isEmpty ? "The archive list did not load" : "No archive works in the list")
            WidgetCenter.shared.reloadTimelines(ofKind: "com.psychedluxuries.dev.ref.piece")
            return
        }
        var names: [String] = []
        for (i, w) in works.enumerated() {
            await RefImages.save(LibraryData.shared.media(w, model: model).still, to: RefSet.archiveURL(i), side: 460)   // the small card, 474 px
            names.append(String((w.name ?? w.sub ?? "Archive piece").prefix(40)))
        }
        if let u = RefSet.archiveNamesURL, let data = try? JSONEncoder().encode(names) { try? data.write(to: u, options: .atomic) }
        UserDefaults.standard.set(today, forKey: key)
        WidgetCenter.shared.reloadTimelines(ofKind: "com.psychedluxuries.dev.ref.piece")
    }

    /// Drop day ends once its time has passed: it says "On the shop now" for an hour, then leaves (S365).
    nonisolated static func endDropDays() async {
        for a in Activity<DropDayAttributes>.activities where a.attributes.at <= .now && !a.content.state.live {
            await a.end(.init(state: .init(live: true), staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(3600)))
        }
    }
}
