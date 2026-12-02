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
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }   // support and member mail already raise theirs (AppleWatch)
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh {
        await state.loadMessages(model: model)
        await state.loadAhead(model: model)
        state.scheduleNotices()
        let n = state.support.count + state.unread.count
        return SectionRefresh(badge: n > 0 ? n : nil, notify: [])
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

    // Duet's tap rows (S361·c3a9 lane duet-card). The words are a closed set, never SEND, money, ads or pins.
    struct DuetRow: Decodable, Identifiable {
        let id: String, what: String, words: [String]
        var tapped: Tapped?
        struct Tapped: Decodable { let word: String }
    }
    struct DuetFeed: Decodable { var pulse: [String] = []; var rows: [DuetRow] = []; var updated: String = "" }
    static let duetWords: Set<String> = ["APPROVE", "SKIP", "LATER", "DONE", "HOLD", "DO", "DROP"]
    var duet = DuetFeed()
    var duetNote: String?
    /// The row he just tapped, open for undo for 10 seconds.
    var undoRow: String?

    func loadDuet(model: AppModel) async {
        do {
            var feed = try await Console.get("api/pldev/duet", DuetFeed.self, model: model)
            feed.rows = feed.rows.map { var r = $0; r = DuetRow(id: r.id, what: r.what, words: r.words.filter { Self.duetWords.contains($0) }, tapped: r.tapped); return r }
            let d = UserDefaults.standard
            if !feed.updated.isEmpty, feed.updated != d.string(forKey: "pldev.duet.seen") {
                d.set(feed.updated, forKey: "pldev.duet.seen")
                await noticeDuet(feed)
            }
            duet = feed; duetNote = nil
        } catch { duetNote = "Duet did not answer, so this may be old. \(plainSentence(error))" }
    }

    /// One local notice when the feed changes, at most 5 a day (his attention is the budget).
    private func noticeDuet(_ feed: DuetFeed) async {
        let d = UserDefaults.standard, key = "pldev.duet.notices", today = Self.day(0)
        guard d.bool(forKey: "pldev.notify"), !feed.rows.isEmpty else { return }
        let seen = d.string(forKey: key + ".day") == today ? d.integer(forKey: key) : 0
        guard seen < 5 else { return }
        d.set(today, forKey: key + ".day"); d.set(seen + 1, forKey: key)
        let open = feed.rows.filter { $0.tapped == nil }.count
        guard open > 0 else { return }
        _ = await NotificationHub.shared.post(id: "needs.duet", title: "Duet", body: "\(open) waiting on a tap.", category: nil, link: nil)
    }

    func tapDuet(_ row: DuetRow, _ word: String, model: AppModel) async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": row.id, "word": word], model: model)
            duetNote = nil
            await loadDuet(model: model)
            undoRow = row.id
            Task { try? await Task.sleep(for: .seconds(10)); if undoRow == row.id { undoRow = nil } }
        } catch { duetNote = "Not sent: \(error.localizedDescription) The row stays." }
    }

    func undoDuet(_ row: DuetRow, model: AppModel) async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": row.id, "undo": true], model: model)
            undoRow = nil; duetNote = nil
            await loadDuet(model: model)
        } catch { duetNote = "Not undone: \(error.localizedDescription)" }
    }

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
        let center = UNUserNotificationCenter.current(), d = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers: d.stringArray(forKey: "pldev.needs.notified") ?? [])
        var set: [String] = []
        defer { d.set(set, forKey: "pldev.needs.notified") }
        guard d.bool(forKey: "pldev.notify") else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.pacific
        func add(_ id: String, _ title: String, _ body: String, at when: Date) {
            guard when > Date() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            parts.timeZone = Self.pacific
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            set.append(id)
        }
        for item in calendar.items where item.done == 0 {
            let p = item.date.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3, let due = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 16, minute: 20)),
                  let early = cal.date(byAdding: .day, value: -2, to: due), set.count < 20 else { continue }   // iOS keeps 64 in all
            add("needs-due-\(item.id)", "Due in two days", item.title, at: early)
        }
        let waiting = approvals.drafts.count + approvals.reports.count + support.count + unread.count + (board?.rows.count ?? 0)
        if waiting > 0, let next = cal.nextDate(after: Date(), matching: DateComponents(hour: 16, minute: 30), matchingPolicy: .nextTime) {
            add("needs-shift", "Needs you", "\(waiting) waiting on you, \(ahead.count) coming up.", at: next)
        }
    }

    func done(_ item: CalendarItem, model: AppModel) async {
        let saved = await calendar.send(["action": "done", "id": item.id], model: model)
        if !saved { problem = "Not saved. Try again." }
        scheduleNotices()
    }

    func load(model: AppModel) async {
        await approvals.load(model: model)
        await loadMessages(model: model)
        await loadAhead(model: model)
        await loadDuet(model: model)
        let day = try? await Console.get("api/day-plan", HouseModel.Plan.self, model: model)
        if let day { plan = (day.tasks ?? []).filter { $0.status != "done" && $0.status != "skipped" } }
        // an empty screen must not read as "nothing waits" when nothing answered
        problem = approvals.result != nil || board == nil || day == nil || !calendar.loaded
            ? "Some lists did not answer, so this may not be everything. Pull to try again." : nil
        loaded = true
        scheduleNotices()
    }

    func done(_ task: HouseModel.PlanTask, model: AppModel) async {
        do {
            try await Console.post("api/day-plan/complete", ["id": task.id, "status": "done"], model: model)
            plan.removeAll { $0.id == task.id }
        } catch { problem = "Not saved. \(error.localizedDescription)" }
    }
}

struct NeedsView: View {
    let model: AppModel
    let state: NeedsModel
    private static let shown = 10

    var body: some View {
        List { Group {
            if let p = state.problem { Text(p).plFont(.footnote).foregroundStyle(.secondary) }
            if !state.loaded { ProgressView("Looking everywhere") }
            else if nothing && state.problem == nil { Text("Nothing is waiting on you.").plFont(.callout) }
            duetCard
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
            && (state.board?.rows.isEmpty ?? true) && state.plan.isEmpty && state.ahead.isEmpty && state.look.isEmpty && state.pages.isEmpty && state.duet.rows.isEmpty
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

    @ViewBuilder private var duetCard: some View {
        if !state.duet.rows.isEmpty || !state.duet.pulse.isEmpty || state.duetNote != nil {
            Section {
                ForEach(state.duet.pulse, id: \.self) { Text($0).plFont(.footnote) }
                if let n = state.duetNote { Text(n).plFont(.footnote).foregroundStyle(.secondary) }
                ForEach(state.duet.rows) { r in
                    DuetRowView(row: r, undoable: state.undoRow == r.id,
                                tap: { w in Task { await state.tapDuet(r, w, model: model) } },
                                undo: { Task { await state.undoDuet(r, model: model) } })
                }
            } header: { Text("Duet") } footer: { Text("A tap reaches Duet within minutes. Sending a draft stays in Duet's own chat.") }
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
                ForEach(state.ahead) { item in
                    HStack(alignment: .top) {
                        row(item.date < CalendarModel.today ? "exclamationmark.circle" : "calendar.badge.clock",
                            Self.when(item.date), item.title, lines: nil)
                        Spacer(minLength: 8)
                        Button("Done") { Task { await state.done(item, model: model) } }.buttonStyle(.bordered).frame(minHeight: PLMetric.touch)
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
                ForEach(Array(b.rows.enumerated()), id: \.offset) { _, r in
                    row(r.call ? "questionmark.circle" : "hand.raised", r.call ? "Your call" : "Your hands", r.text, lines: nil)
                }
                if let link = b.link { Link("Open the board", destination: link).frame(minHeight: PLMetric.touch) }
            } header: { Text("Your hands and your calls") } footer: { Text("From the board, \(b.pulled).") }
        }
    }

    @ViewBuilder private var today: some View {
        if !state.plan.isEmpty {
            Section("Today") {
                ForEach(state.plan) { t in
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
                        Button("Done") { Task { await state.done(t, model: model) } }.buttonStyle(.bordered).frame(minHeight: PLMetric.touch)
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

/// One Duet row: its words as buttons, or what he tapped with a 10 second undo. Kept apart so the compiler checks it alone.
private struct DuetRowView: View {
    let row: NeedsModel.DuetRow
    let undoable: Bool
    let tap: (String) -> Void
    let undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.what).plFont(.callout)
            if let t = row.tapped { sent(t.word) } else { words }
        }
    }

    private func sent(_ word: String) -> some View {
        HStack {
            Text("\(word.capitalized) sent").plFont(.footnote).foregroundStyle(.secondary)
            if undoable { Button("Undo", action: undo).buttonStyle(.bordered) }
        }
        .frame(minHeight: PLMetric.touch)
    }

    private var words: some View {
        HStack {
            ForEach(row.words, id: \.self) { w in
                if w == "APPROVE" || w == "DO" {
                    Button(w.capitalized) { tap(w) }.buttonStyle(.borderedProminent)
                } else {
                    Button(w.capitalized) { tap(w) }.buttonStyle(.bordered)
                }
            }
        }
        .frame(minHeight: PLMetric.touch)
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
