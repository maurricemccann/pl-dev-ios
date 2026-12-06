import Foundation
import ActivityKit

/// The reference set's money tiles (S365): the year's paid total, the line it is measured against and the next Friday
/// drop, from pl-cron `api/widget/performance` (the same read as the Performance page). At most once every 30 minutes.
@MainActor enum RefSetFeed {
    private static var last: Date?

    private struct Reply: Decodable {
        struct Line: Decodable { let amount: Double; let label: String }
        struct Money: Decodable { let ytd: Double?; let month: Double?; let orders_ytd: Int?; let lines: [Line]? }
        struct Drop: Decodable { let at: String; let week: Int; let products: [String] }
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
        await endDropDays()
    }

    /// Drop day ends once its time has passed: it says "On the shop now" for an hour, then leaves (S365).
    nonisolated static func endDropDays() async {
        for a in Activity<DropDayAttributes>.activities where a.attributes.at <= .now && !a.content.state.live {
            await a.end(.init(state: .init(live: true), staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(3600)))
        }
    }
}
