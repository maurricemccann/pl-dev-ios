import AVKit
import SwiftUI
import UserNotifications

// "Needs you" (his ask 11-25, S353: "A founders reminder app in pl dev ... anything that needs my attention my hands or my eyes").
// One screen over what the app already reads: drafts to look at (played here, with sound), messages waiting, the board's rows
// for his hands and his calls, today's plan, and what is coming up on the shared calendar (deadlines and renewals).

@MainActor enum NeedsSection: PLSection {
    static let manifest = SectionManifest(id: "needs", title: "Needs you", symbol: "bell.badge", needsKeys: [], needsOrigins: ["console", "cron"])
    static let state = NeedsModel()

    static func makeRoot(model: AppModel) -> AnyView { AnyView(NeedsView(model: model, state: state)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    // support and member mail already raise theirs (AppleWatch). Action Buttons phase 2 (spec S361, his "Phase 2s now" 12-04):
    // one notice per new draft or board task, and the two-days-ahead deadline notice, each with its own words.
    // Approve and Done ask for Face ID first; Pinterest pins, ads, money and sends never get a button here.
    static func notificationCategories() -> Set<UNNotificationCategory> {
        NotificationHub.itemActions["needs.approve"] = { await state.noticeDraft($0, "approve") }
        NotificationHub.itemActions["needs.hold"] = { await state.noticeDraft($0, "hold") }
        NotificationHub.itemActions["needs.taskDone"] = { await state.noticeTask($0, done: true) }
        NotificationHub.itemActions["needs.skip"] = { await state.noticeTask($0, done: false) }
        NotificationHub.itemActions["needs.dueDone"] = { await state.noticeDue($0, snooze: false) }
        NotificationHub.itemActions["needs.snooze"] = { await state.noticeDue($0, snooze: true) }
        NotificationHub.itemActions["needs.keep"] = { await state.noticeCurate($0, "keep") }
        NotificationHub.itemActions["needs.cut"] = { await state.noticeCurate($0, "cut") }
        func act(_ id: String, _ title: String, _ icon: String, auth: Bool = false) -> UNNotificationAction {
            UNNotificationAction(identifier: id, title: title, options: auth ? [.authenticationRequired] : [], icon: UNNotificationActionIcon(systemImageName: icon))
        }
        return [
            UNNotificationCategory(identifier: "needs.draft", actions: [act("needs.approve", "Approve", "checkmark", auth: true), act("needs.hold", "Hold", "pause")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "needs.task", actions: [act("needs.taskDone", "Done", "checkmark", auth: true), act("needs.skip", "Skip", "forward")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "needs.deadline", actions: [act("needs.dueDone", "Done", "checkmark", auth: true), act("needs.snooze", "Snooze 1 day", "clock")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "needs.curate", actions: [act("needs.keep", "Keep", "checkmark", auth: true), act("needs.cut", "Cut", "xmark", auth: true)], intentIdentifiers: []),
        ]
    }
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh {
        await state.approvals.load(model: model)   // the do-it slots name a draft (S367)
        await state.loadMessages(model: model)
        await state.loadAhead(model: model)
        await DuetModel.shared.load(model: model)   // Duet's card lives on Today; the notice is raised from here too
        await state.prefetchCurate(model: model)
        state.scheduleNotices()
        let fresh = await state.newItemNotices(model: model)
        let n = state.support.count + state.unread.count
        return SectionRefresh(badge: n > 0 ? n : nil, notify: fresh)
    }
}

@MainActor @Observable final class NeedsModel {
    var support: [SupportView.Message] = []
    var unread: [InboxView.Thread] = []
    var board: PerformancePage.BoardRows?
    var plan: [HouseModel.PlanTask] = []
    /// Board items carrying a picture or a video of the house's own public files.
    var look: [Look] = []
    /// Board items that link to a page on his site, to open and check (his ask 12-01, S359: "open pl dev and check what needs my eyes").
    var pages: [Look] = []
    struct Look: Identifiable { let url: URL, title: String; var id: URL { url } }
    let calendar = CalendarModel()
    var loaded = false
    var problem: String?
    /// Drafts, and the approve and hold calls, are the Approvals room's own.
    let approvals = ApprovalsModel()

    func loadMessages(model: AppModel) async {
        if let rows = try? await Console.q("contact", [SupportView.Message].self, model: model) { support = rows.filter { $0.status != "resolved" } }
        if let out = try? await Console.get("api/dm/threads", InboxView.Out.self, model: model) { unread = (out.threads ?? []).filter { ($0.unread ?? 0) > 0 } }
    }

    /// Overdue by up to three days, or due within two weeks.
    var ahead: [CalendarItem] {
        let from = Self.day(-3), to = Self.day(14)
        return calendar.items.filter { $0.done == 0 && $0.date >= from && $0.date <= to }
    }

    private static let pacific = TimeZone(identifier: "America/Los_Angeles") ?? .current
    private static func day(_ offset: Int) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = pacific
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date().addingTimeInterval(Double(offset) * 86400))
    }

    func loadAhead(model: AppModel) async {
        if let b = await PerformancePage.readBoard(model) { board = b }
        await calendar.load(model: model, from: CalendarModel.thisMonth)
        look = await Self.links("eyes", model: model) ?? look
        pages = await Self.links("pages", model: model) ?? pages
    }

    /// A pushed note of "url|title" lines (sync-captures.ps1). nil when it could not be read, so the last list stays.
    private static func links(_ key: String, model: AppModel) async -> [Look]? {
        struct Tail: Decodable { let text: String }
        guard let http = model.http,
              let d = try? await http.send(RequestPlan(origin: "cron", path: "api/widget/note", query: ["t": key])),
              let t = try? JSONDecoder().decode(Tail.self, from: d) else { return nil }
        return t.text.split(separator: "\n").compactMap { line -> Look? in
            let p = line.split(separator: "|", maxSplits: 1).map(String.init)
            guard p.count == 2, let url = URL(string: p[0]), url.scheme == "https" else { return nil }
            return Look(url: url, title: p[1])
        }
    }

    /// Two kinds of notice on the phone: anything due, two days ahead at 4:20 PM Pacific; and a count at the next 4:30 PM.
    func scheduleNotices() {
        if UserDefaults.standard.string(forKey: "simLink") != nil { return }   // a picture run: the notification service never answers on the CI simulator and this call waits on it (run 49272558623 froze here, as RisingScale did in S367)
        let center = UNUserNotificationCenter.current(), d = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers: d.stringArray(forKey: "pldev.needs.notified") ?? [])
        var set: [String] = []
        defer { d.set(set, forKey: "pldev.needs.notified") }
        guard d.bool(forKey: "pldev.notify") else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.pacific
        func add(_ id: String, _ title: String, _ body: String, at when: Date, category: String? = nil) {
            guard when > Date() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let category { content.categoryIdentifier = category }
            var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            parts.timeZone = Self.pacific
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            set.append(id)
        }
        for item in calendar.items where item.done == 0 {
            let p = item.date.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3, let due = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 16, minute: 20)),
                  let early = cal.date(byAdding: .day, value: -2, to: due), set.count < 20 else { continue }   // iOS keeps 64 in all
            add("needs-due-\(item.id)", "Due in two days", item.title, at: early, category: "needs.deadline")
        }
        // Do-it slots (S367, his ask 12-08, Plans/SPEC — PL DEV DO-IT SLOTS (S367).md): replaces the one 4:30 PM count. Each slot is a
        // moment he is already in (home: 3, 8, 11 PM; work night: 4:45 PM, then his breaks 7:45 PM, 10 PM, 1:15 AM) and holds ONE task.
        let tasks = slotTasks
        var planned: [[String]] = []
        let works = Set((-1...1).map { Self.day($0) }.filter { workNight($0) })
        for (i, when) in Self.slotTimes(cal: cal, workDays: works).prefix(6).enumerated() where i < tasks.count {
            let t = tasks[i]
            let content = UNMutableNotificationContent()
            content.title = t.title; content.body = t.body; content.sound = .default
            if let c = t.category { content.categoryIdentifier = c }
            content.userInfo = [NotificationHub.linkKey: t.link]
            if let shot = t.image {   // a curate needs the piece on the notice; the system takes the file, so it gets its own copy
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("needs-curate-\(i)." + shot.pathExtension)
                try? FileManager.default.removeItem(at: copy)
                if (try? FileManager.default.copyItem(at: shot, to: copy)) != nil, let a = try? UNNotificationAttachment(identifier: "piece", url: copy) { content.attachments = [a] }
            }
            var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            parts.timeZone = Self.pacific
            let id = t.id + "#slot\(i)"
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            set.append(id)
            planned.append([t.id, String(when.timeIntervalSince1970)])
        }
        // Phase 3: the slots that already fired stay in the log (3 days), the coming ones are replaced by this plan.
        let now = Date().timeIntervalSince1970
        let fired = Self.slotLog().filter { $0.at <= now && $0.at > now - 3 * 86_400 }.map { [$0.id, String($0.at)] }
        d.set(fired + planned, forKey: Self.slotLogKey)
    }

    private static let slotLogKey = "pldev.needs.slotLog", doneDaysKey = "pldev.needs.doneDays"
    private static func slotLog() -> [(id: String, at: Double)] {
        ((UserDefaults.standard.array(forKey: slotLogKey) as? [[String]]) ?? []).compactMap { e in
            e.count == 2 ? Double(e[1]).map { (id: e[0], at: $0) } : nil
        }
    }

    /// The tally (phase 3): a day counts when one slot's task was done from its notice. No streak, nothing lost by a quiet day.
    var doneDays: Int { Set(UserDefaults.standard.stringArray(forKey: Self.doneDaysKey) ?? []).count }
    private func countToday() {
        var days = Set(UserDefaults.standard.stringArray(forKey: Self.doneDaysKey) ?? [])
        days.insert(Self.day(0))
        UserDefaults.standard.set(Array(days.sorted().suffix(400)), forKey: Self.doneDaysKey)
    }

    /// The next piece to curate, with its picture already on the phone so a slot notice can show it (phase 2).
    /// Only when the Library has been read this launch: a slot never costs its own download of the whole index.
    private(set) var curateShot: (item: LibraryItem, file: URL)?
    func prefetchCurate(model: AppModel) async {
        let lib = LibraryData.shared
        guard lib.marksLoaded else { curateShot = nil; return }
        if let c = curateShot, lib.marks[c.item.vault_id] == nil { return }   // still waiting: keep it
        curateShot = nil
        for it in CurateQueue.build(.everything, items: lib.items, marks: lib.marks).prefix(8) {
            guard let still = lib.media(it, model: model).still,
                  let (data, resp) = try? await URLSession.shared.data(from: still),
                  (resp as? HTTPURLResponse)?.statusCode == 200, data.count > 1000 else { continue }
            let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("needs-curate." + (still.pathExtension.isEmpty ? "jpg" : still.pathExtension))   // the system reads the type from the name
            guard (try? data.write(to: file, options: .atomic)) != nil else { continue }
            curateShot = (it, file)
            return
        }
    }

    struct SlotTask { let id: String; let title: String; let body: String; let category: String?; let link: String; var image: URL? = nil }

    /// One small task per slot, in the order of what it unblocks: due soon, a draft holding up the queue, a GlyphBot question, a board row.
    var slotTasks: [SlotTask] {
        let needs = "pldev://section/needs"
        var out: [SlotTask] = calendar.items.filter { $0.done == 0 && $0.kind != "shifts" && $0.date >= Self.day(-3) && $0.date <= Self.day(2) }
            .map { SlotTask(id: "needs-due-\($0.id)", title: "Due soon", body: $0.title, category: "needs.deadline", link: needs) }
        out += approvals.drafts.filter { $0.platform?.lowercased() != "pinterest" }.prefix(3).map {   // a Pin always waits for his tap on the row
            SlotTask(id: "needs.draft.\($0.id)", title: "One draft, one tap",
                     body: [$0.platform?.capitalized, $0.title].compactMap { $0 }.joined(separator: " · ") + ". Approve or Hold right here.", category: "needs.draft", link: needs)
        }
        let lastSit = UserDefaults.standard.double(forKey: "glyphbot.at")
        if lastSit == 0 || Self.dayOf(Date(timeIntervalSince1970: lastSit)) != Self.day(0) {
            out.append(SlotTask(id: "needs.glyphbot", title: "Two minutes with GlyphBot", body: "One question. Some come with answers to tap.", category: nil, link: "pldev://section/glyphbot"))
        }
        if let c = curateShot {   // phase 2: one piece, Keep or Cut on the notice itself
            out.append(SlotTask(id: "needs.curate.\(c.item.vault_id)", title: "One piece: keep or cut",
                                body: (c.item.name ?? "A piece from the library") + ". Press and hold to see it, then Keep or Cut.",
                                category: "needs.curate", link: "pldev://section/curate", image: c.file))
        }
        out += (board?.rows ?? []).filter { !$0.call }.prefix(2).map {
            SlotTask(id: "needs.task.\(Self.stableID($0.text))", title: "Your hands", body: $0.text, category: "needs.task", link: needs)
        }
        // phase 3: a task handed over in 2 slots and left moves up one place
        let passes = SlotOrder.passes(log: Self.slotLog(), now: Date().timeIntervalSince1970, waiting: Set(out.map(\.id)))
        guard !passes.isEmpty else { return out }
        let byID = Dictionary(out.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return SlotOrder.aged(out.map(\.id), passes: passes).compactMap { byID[$0] }
    }

    /// Work nights come from the shared calendar's "shifts" items ("Work, 5:30 PM"). shortcut: only this month is loaded, so the first
    /// night of next month reads as a home day until the month turns; load two months if that matters.
    private func workNight(_ day: String) -> Bool {
        calendar.items.contains { $0.kind == "shifts" && $0.title.hasPrefix("Work") && $0.covers(day) }
    }

    static func slotTimes(cal: Calendar, workDays: Set<String>) -> [Date] {
        var out: [Date] = []
        for offset in -1...1 {
            guard let base = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date())) else { continue }
            let times: [(Int, Int, Int)] = workDays.contains(dayOf(base)) ? [(0, 16, 45), (0, 19, 45), (0, 22, 0), (1, 1, 15)] : [(0, 15, 0), (0, 20, 0), (0, 23, 0)]
            for (plus, h, m) in times {
                if let d = cal.date(byAdding: .day, value: plus, to: base), let t = cal.date(bySettingHour: h, minute: m, second: 0, of: d), t > Date() { out.append(t) }
            }
        }
        return out.sorted()
    }

    static func dayOf(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.timeZone = pacific; f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// A slot notice carries "#slotN" after the item's own id; the buttons act on the item.
    static func baseID(_ id: String) -> String { String(id.split(separator: "#").first ?? Substring(id)) }

    func done(_ item: CalendarItem, model: AppModel) async -> String? {
        let saved = await calendar.send(["action": "done", "id": item.id], model: model)
        scheduleNotices()
        return saved ? nil : "Not saved. Try again."
    }

    func load(model: AppModel) async {
        await approvals.load(model: model)
        await loadMessages(model: model)
        await loadAhead(model: model)
        let day = try? await Console.get("api/day-plan", HouseModel.Plan.self, model: model)
        if let day { plan = (day.tasks ?? []).filter { $0.status != "done" && $0.status != "skipped" } }
        // an empty screen must not read as "nothing waits" when nothing answered
        problem = approvals.result != nil || board == nil || day == nil || !calendar.loaded
            ? "Some lists did not answer, so this may not be everything. Pull to try again." : nil
        loaded = true
        await prefetchCurate(model: model)
        scheduleNotices()
    }

    func done(_ task: HouseModel.PlanTask, model: AppModel) async -> String? {
        do {
            try await Console.post("api/day-plan/complete", ["id": task.id, "status": "done"], model: model)
            plan.removeAll { $0.id == task.id }
            return nil
        } catch { return "Not saved. \(error.localizedDescription)" }
    }

    // Action Buttons, phase 1 (spec `Plans/SPEC — PL DEV ACTION BUTTONS (S361).md`, his "Build both phase 1s" 12-04):
    // a tap waits 10 seconds with Undo before it is sent; a failed send keeps the item and says so.
    struct Pending: Equatable { let id: String; let line: String }
    var pending: Pending?
    var said: String?
    private var pendingRun: (() async -> String?)?
    private var pendingTask: Task<Void, Never>?

    func tap(_ id: String, _ line: String, _ run: @escaping () async -> String?) {
        flush()
        pending = Pending(id: id, line: line)
        pendingRun = run
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func undo() { pendingTask?.cancel(); pending = nil; pendingRun = nil }

    /// Sends the waiting tap now (its 10 seconds ran out, or a second tap came).
    private func flush() {
        pendingTask?.cancel()
        guard let run = pendingRun, let line = pending?.line else { return }
        pendingRun = nil
        pending = nil
        Task {
            if let fail = await run() { problem = fail; said = nil } else { said = line }
        }
    }

    /// Board rows he settled on the phone: Done hides a row for good (the next session reads the note), Skip until tomorrow.
    private static let settledKey = "pldev.needs.settled"
    private var settled: [String: String] = (UserDefaults.standard.dictionary(forKey: NeedsModel.settledKey) as? [String: String]) ?? [:]
    func shows(_ text: String) -> Bool { pending?.id != "board:" + text && (settled[text].map { $0 <= Self.day(0) } ?? true) }
    func settle(_ text: String, until: String) {
        settled[text] = until
        let live = Set(board?.rows.map(\.text) ?? [])
        settled = settled.filter { live.contains($0.key) || $0.key == text }   // rows gone from the board drop out
        UserDefaults.standard.set(settled, forKey: Self.settledKey)
    }
    static var tomorrow: String { day(1) }

    /// A one-line note into the vault's for-claude inbox (capture route pl-note:claude), read at the next session's open.
    func toClaude(_ text: String, model: AppModel) async -> String? {
        guard let http = model.http, let write = model.config?.key("widgetWrite"),
              let body = try? JSONSerialization.data(withJSONObject: ["text": text, "source": "pl-note", "target": "claude"]) else {
            return "Not sent: this phone has no write key."
        }
        do {
            _ = try await http.send(RequestPlan(origin: "cron", method: "POST", path: "api/widget/capture",
                                                headers: ["content-type": "application/json"], body: body),
                                    idempotent: false, extraHeaders: ["Authorization": "Bearer " + write])
            return nil
        } catch { return "Not sent. \(error.localizedDescription)" }
    }

    // Phase 2: one notice per item that is new since the last poll, five a day at most (his attention is the budget).
    // The first poll on a phone only learns what is there, so an install never floods him.
    private static let seenKey = "pldev.needs.seen", textKey = "pldev.needs.noticeText", dayKey = "pldev.needs.noticeDay"

    func newItemNotices(model: AppModel) async -> [LocalNotice] {
        struct D: Decodable { let drafts: [ApprovalsModel.Draft]? }
        guard let pending = try? await Console.get("api/drafts/pending", D.self, model: model, query: ["limit": "40"]) else { return [] }
        let drafts = (pending.drafts ?? []).filter { $0.platform?.lowercased() != "pinterest" }   // a Pin always waits for his tap on the row
        var current: [(id: String, text: String, category: String)] = drafts.map {
            ("needs.draft.\($0.id)", [$0.platform?.capitalized, $0.title].compactMap { $0 }.joined(separator: " · "), "needs.draft")
        }
        for r in board?.rows ?? [] where !r.call { current.append(("needs.task.\(Self.stableID(r.text))", r.text, "needs.task")) }
        let d = UserDefaults.standard
        let first = d.object(forKey: Self.seenKey) == nil
        var seen = Set(d.stringArray(forKey: Self.seenKey) ?? [])
        var texts = (d.dictionary(forKey: Self.textKey) as? [String: String]) ?? [:]
        let live = Set(current.map(\.id))
        texts = texts.filter { live.contains($0.key) }
        let parts = (d.string(forKey: Self.dayKey) ?? "").split(separator: ":")
        var used = parts.count == 2 && String(parts[0]) == Self.day(0) ? Int(parts[1]) ?? 0 : 0
        var out: [LocalNotice] = []
        for c in current where !seen.contains(c.id) {
            seen.insert(c.id)
            texts[c.id] = c.text
            guard !first, used < 5 else { continue }
            used += 1
            out.append(LocalNotice(id: c.id, title: c.category == "needs.draft" ? "A draft to look at" : "Your hands", body: c.text,
                                   category: c.category, link: .section(id: "needs", path: [], query: [:])))
        }
        d.set(Array(seen.intersection(live)), forKey: Self.seenKey)
        d.set(texts, forKey: Self.textKey)
        d.set("\(Self.day(0)):\(used)", forKey: Self.dayKey)
        return out
    }

    /// The same row text gives the same id on every launch (Swift's hashValue changes per launch).
    static func stableID(_ s: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 36)
    }

    private func confirm(_ title: String, _ body: String) async {
        _ = await NotificationHub.shared.post(id: "needs.said", title: title, body: body, category: nil, link: nil)
    }
    private func noticeText(_ id: String) -> String { ((UserDefaults.standard.dictionary(forKey: Self.textKey) as? [String: String]) ?? [:])[id] ?? "" }

    func noticeDraft(_ noticeID: String, _ action: String) async {
        let noticeID = Self.baseID(noticeID)
        await AppModel.shared.restoreIfNeeded()
        let id = String(noticeID.dropFirst("needs.draft.".count))
        do {
            try await Console.post("api/drafts/moderate", ["draft_id": id, "action": action], model: AppModel.shared)
            approvals.drafts.removeAll { $0.id == id }
            countToday()
            await confirm(action == "approve" ? "Approved" : "Held", noticeText(noticeID))
        } catch { await confirm("Not saved", "Open Needs you and try again. \(error.localizedDescription)") }
    }

    func noticeTask(_ noticeID: String, done: Bool) async {
        let noticeID = Self.baseID(noticeID)
        await AppModel.shared.restoreIfNeeded()
        let text = noticeText(noticeID)
        guard !text.isEmpty else { await confirm("Not saved", "That row has left the board. Open Needs you."); return }
        if !done { settle(text, until: Self.tomorrow); await confirm("Skipped until tomorrow", text); return }
        if let fail = await toClaude("Done from his phone (notice): " + text, model: AppModel.shared) { await confirm("Not sent", fail); return }
        settle(text, until: "9999-12-31")
        countToday()
        await confirm("Done, the PC hears at the next open", text)
    }

    /// Keep or Cut from a slot notice: one write to the same taste store Curate uses.
    func noticeCurate(_ noticeID: String, _ verdict: String) async {
        let vault = String(Self.baseID(noticeID).dropFirst("needs.curate.".count))
        await AppModel.shared.restoreIfNeeded()
        let lib = LibraryData.shared
        if !lib.marksLoaded { try? await lib.load(model: AppModel.shared) }   // a cold launch from the notice: the store must be read before a write
        guard !vault.isEmpty, await lib.post(["id": vault, "v": verdict], model: AppModel.shared) else {
            await confirm("Not saved", "Open Curate and mark it there."); return
        }
        lib.marks[vault] = TasteMark(v: verdict, comment: lib.marks[vault]?.comment)
        if curateShot?.item.vault_id == vault { curateShot = nil }
        countToday()
        scheduleNotices()
        await confirm(verdict == "keep" ? "Kept" : "Cut", "Saved to the library.")
    }

    func noticeDue(_ noticeID: String, snooze: Bool) async {
        let noticeID = Self.baseID(noticeID)
        await AppModel.shared.restoreIfNeeded()
        guard let id = Int(noticeID.dropFirst("needs-due-".count)) else { return }
        let ok = await calendar.send(snooze ? ["action": "move", "id": id, "days": 1] : ["action": "done", "id": id], model: AppModel.shared)
        scheduleNotices()
        if ok && !snooze { countToday() }
        await confirm(ok ? (snooze ? "Snoozed a day" : "Done") : "Not saved", ok ? "" : "Open Needs you and try again.")
    }

    func snooze(_ item: CalendarItem, model: AppModel) async -> String? {
        let ok = await calendar.send(["action": "move", "id": item.id, "days": 1], model: model)
        scheduleNotices()
        return ok ? nil : "Not moved. Try again."
    }
}

struct NeedsView: View {
    let model: AppModel
    let state: NeedsModel
    @Environment(\.openURL) private var openURL   // a board row's Open: the site, a PL DEV room, or the vendor page (12-06)
    private static let shown = 10

    var body: some View {
        List { Group {
            if let p = state.problem { Text(p).plFont(.footnote).foregroundStyle(.secondary) }
            if let w = state.pending {
                HStack {
                    Text("\(w.line) in 10 seconds").plFont(.footnote)
                    Spacer(minLength: 8)
                    Button("Undo") { state.undo() }.buttonStyle(.bordered).frame(minHeight: PLMetric.touch)
                }
            } else if let s = state.said { Text(s).plFont(.footnote).foregroundStyle(.secondary) }
            if state.loaded, let next = state.slotTasks.first {   // one next thing (S367): the task the next slot will hand him
                VStack(alignment: .leading, spacing: 6) {
                    Text("Next").plFont(.caption).foregroundStyle(.secondary)
                    Text(next.title).plFont(.headline)
                    Text(next.body).plFont(.callout).lineLimit(3)
                    if next.link.hasSuffix("glyphbot") || next.link.hasSuffix("curate"), let u = URL(string: next.link) {
                        Link(destination: u) { Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }.buttonStyle(.borderedProminent)
                    } else {
                        Text("It is in the list below.").plFont(.footnote).foregroundStyle(.secondary)
                    }
                    if state.doneDays > 0 {
                        Text(state.doneDays == 1 ? "1 day with a slot done" : "\(state.doneDays) days with a slot done").plFont(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if !state.loaded { ProgressView("Looking everywhere") }
            else if nothing && state.problem == nil { Text("Nothing is waiting on you.").plFont(.callout) }
            eyes
            pagesToCheck
            toLook
            messages
            hands
            today
            comingUp
        }.listRowBackground(PLRowGround()) }
        .plGround()
        .plScreenTitle("Needs you")
        .task { await state.load(model: model) }
        .refreshable { await state.load(model: model) }
        .onDisappear { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    private var nothing: Bool {
        state.approvals.drafts.isEmpty && state.approvals.reports.isEmpty && state.support.isEmpty && state.unread.isEmpty
            && (state.board?.rows.isEmpty ?? true) && state.plan.isEmpty && state.ahead.isEmpty && state.look.isEmpty && state.pages.isEmpty
    }

    @ViewBuilder private var pagesToCheck: some View {
        if !state.pages.isEmpty {
            Section {
                ForEach(state.pages) { p in
                    Link(destination: p.url) { row("safari", p.url.path.isEmpty ? "Open" : p.url.path, p.title, lines: 3) }
                        .frame(minHeight: PLMetric.touch)
                }
            } header: { Text("Pages to check") } footer: { Text("Each opens in Safari. Tell me what you see.") }
        }
    }

    @ViewBuilder private var eyes: some View {
        if !state.approvals.drafts.isEmpty {
            Section("Your eyes · \(state.approvals.drafts.count) draft\(state.approvals.drafts.count == 1 ? "" : "s")") {
                ForEach(state.approvals.drafts.prefix(Self.shown)) { d in
                    NeedsDraft(draft: d) { action in Task { await state.approvals.moderate(d, action, model: model) } }
                }
                if let r = state.approvals.result { Text(r).plFont(.footnote) }
                NavigationLink("All approvals") { ApprovalsView(model: model) }.frame(minHeight: PLMetric.touch)
            }
        }
    }

    @ViewBuilder private var toLook: some View {
        if !state.look.isEmpty {
            Section("To look at") {
                ForEach(state.look) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        NeedsMedia(url: item.url, video: ["mp4", "mov", "m4v"].contains(item.url.pathExtension.lowercased()))
                        Text(item.title).plFont(.footnote)
                    }
                }
            }
        }
    }

    @ViewBuilder private var comingUp: some View {
        if !state.ahead.isEmpty {
            Section("Coming up") {
                ForEach(state.ahead.filter { state.pending?.id != "due:\($0.id)" }) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        row(item.date < CalendarModel.today ? "exclamationmark.circle" : "calendar.badge.clock",
                            Self.when(item.date), item.title, lines: nil)
                        HStack {
                            Button("Done") { state.tap("due:\(item.id)", "Done: \(item.title)") { await state.done(item, model: model) } }
                                .buttonStyle(.borderedProminent)
                            Button("Snooze 1 day") { state.tap("due:\(item.id)", "Snoozed a day: \(item.title)") { await state.snooze(item, model: model) } }
                                .buttonStyle(.bordered)
                        }
                        .frame(minHeight: PLMetric.touch)
                    }
                }
            }
        }
    }

    /// "2026-12-07" to "Mon, Dec 7"; today and anything past say so.
    private static func when(_ date: String) -> String {
        if date == CalendarModel.today { return "Today" }
        let read = DateFormatter()
        read.locale = Locale(identifier: "en_US_POSIX")
        read.dateFormat = "yyyy-MM-dd"
        guard let d = read.date(from: date) else { return date }
        let text = d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return date < CalendarModel.today ? "Overdue, \(text)" : text
    }

    @ViewBuilder private var messages: some View {
        if !state.support.isEmpty || !state.unread.isEmpty || !state.approvals.reports.isEmpty {
            Section("Waiting for an answer") {
                ForEach(state.support) { m in
                    NavigationLink { SupportView(model: model) } label: { row("envelope", m.name ?? "Support message", m.message ?? "") }
                }
                ForEach(state.unread) { t in
                    NavigationLink { InboxView(model: model) } label: { row("bubble.left", t.handle ?? "A member", t.last_body ?? "") }
                }
                if !state.approvals.reports.isEmpty {
                    NavigationLink { ApprovalsView(model: model) } label: { row("flag", "Reported posts", "\(state.approvals.reports.count) to look at") }
                }
            }
        }
    }

    @ViewBuilder private var hands: some View {
        if let b = state.board, !b.rows.isEmpty {
            Section {
                ForEach(Array(b.rows.enumerated()).filter { state.shows($0.element.text) }, id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 6) {
                        row(r.call ? "questionmark.circle" : r.check ? "checkmark.circle" : "hand.raised",
                            (r.call ? "Your call" : r.check ? "A check" : "Your hands") + (r.id.map { " · OI-\(String(format: "%03d", $0))" } ?? ""), r.text, lines: nil)
                        HStack {
                            if let u = r.link { Button("Open") { openURL(u) }.buttonStyle(.bordered).accessibilityHint("Opens where this item needs your eyes") }
                            Button("Done") {
                                state.tap("board:" + r.text, "Done, the PC hears at the next open") {
                                    let oi = r.id.map { "OI-\(String(format: "%03d", $0)) " } ?? ""
                                    if let fail = await state.toClaude("Done from his phone (Needs you): " + oi + r.text, model: model) { return fail }
                                    state.settle(r.text, until: "9999-12-31")
                                    return nil
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Skip") {
                                state.tap("board:" + r.text, "Skipped until tomorrow") { state.settle(r.text, until: NeedsModel.tomorrow); return nil }
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(minHeight: PLMetric.touch)
                    }
                }
                if let link = b.link { Link("Open the board", destination: link).frame(minHeight: PLMetric.touch) }
            } header: { Text("Your hands and your calls") } footer: { Text("From the board, \(b.pulled).") }
        }
    }

    @ViewBuilder private var today: some View {
        if !state.plan.isEmpty {
            Section("Today") {
                ForEach(state.plan.filter { state.pending?.id != "plan:\($0.id)" }) { t in
                    HStack(alignment: .top) {
                        if let link = t.link {
                            Button { model.open(link) } label: {
                                HStack(alignment: .top) {
                                    row("calendar", t.time_pt ?? t.slot ?? "Today", t.title ?? "", lines: nil)
                                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary).padding(.top, 4).accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityHint(t.action_label ?? "Opens where this is done")
                        } else {
                            row("calendar", t.time_pt ?? t.slot ?? "Today", t.title ?? "", lines: nil)
                        }
                        Spacer(minLength: 8)
                        Button("Done") { state.tap("plan:\(t.id)", "Done: \(t.title ?? "task")") { await state.done(t, model: model) } }
                            .buttonStyle(.bordered).frame(minHeight: PLMetric.touch)
                    }
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ text: String, lines: Int? = 2) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(PLTone.accent).frame(width: 22).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).plFont(.callout, emphasized: true)
                if !text.isEmpty { Text(text).plFont(.footnote).foregroundStyle(.secondary).lineLimit(lines) }
            }
        }
    }
}

/// One draft, seen and heard here: the picture, or the video with its own sound, then Approve or Hold.
private struct NeedsDraft: View {
    let draft: ApprovalsModel.Draft
    let act: (String) -> Void
    @State private var acted = 0

    init(draft: ApprovalsModel.Draft, act: @escaping (String) -> Void) { self.draft = draft; self.act = act }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = draft.media_url, let url = URL(string: s), url.scheme == "https" {
                NeedsMedia(url: url, video: draft.media_type == "video", stop: acted)
            }
            Text([draft.platform?.capitalized, draft.title].compactMap { $0 }.joined(separator: " · ")).plFont(.callout, emphasized: true)
            if let c = draft.caption, !c.isEmpty { Text(c).plFont(.footnote).lineLimit(6) }
            HStack {
                Button("Approve") { acted += 1; act("approve") }.buttonStyle(.borderedProminent)
                Button("Hold") { acted += 1; act("hold") }.buttonStyle(.bordered)
            }
            .frame(minHeight: PLMetric.touch)
        }
    }
}

/// A picture, or a video that plays here with its sound. A change of `stop` pauses it.
private struct NeedsMedia: View {
    let url: URL
    let video: Bool
    var stop: Int
    @State private var player: AVPlayer?

    init(url: URL, video: Bool, stop: Int = 0) { self.url = url; self.video = video; self.stop = stop }

    var body: some View {
        Group {
            if video {
                if let player {
                    VideoPlayer(player: player).frame(height: 360)
                } else {
                    Button {
                        try? AVAudioSession.sharedInstance().setCategory(.playback)   // he hears it with the silent switch on
                        let p = AVPlayer(url: url)
                        player = p
                        p.play()
                    } label: { Label("Play with sound", systemImage: "play.circle.fill").frame(maxWidth: .infinity, minHeight: 120) }
                    .buttonStyle(.bordered)
                }
            } else {
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Color.secondary.opacity(0.15).frame(height: 200) }
                    .frame(maxHeight: 360).frame(maxWidth: .infinity)
            }
        }
        .onChange(of: stop) { player?.pause() }
        .onDisappear { player?.pause() }
    }
}
