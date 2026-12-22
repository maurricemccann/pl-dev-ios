import SwiftUI
import UserNotifications

/// Jarvis: the PC board (jarvis-os, the V.A.U.L.T.) in his pocket, over the "board" address in his config (his ask 12-02, S361:
/// "a Jarvis OS app and tile for PL DEV ... the phone version that gets connected over Tailscale"). Five rooms: the Standing,
/// the inbox the board escalates, approvals (his tap), Ask (typed or held to talk), and his tasks. No key: the board is keyless
/// on his own network by his ruling; the address arrives from the config, never from this public repo.
@MainActor enum JarvisSection: PLSection {
    static let manifest = SectionManifest(id: "jarvis", title: "Psyclaupse", symbol: "waveform.circle", needsKeys: [], needsOrigins: ["board"])
    static func makeRoot(model: AppModel) -> AnyView { AnyView(JarvisHome(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }   // the board already pushes through pl-cron
    static func handle(link: DeepLink, model: AppModel) -> Bool {
        if case .section(_, let path, _) = link, let first = path.first, let room = JarvisRoom(rawValue: first) { JarvisHome.start = room }
        return true
    }
    static func refresh(model: AppModel) async -> SectionRefresh {
        // the badge is what waits on his tap: approvals pending
        let a = try? await Jarvis.get("api/approvals", Jarvis.Approvals.self, model: model)
        return SectionRefresh(badge: a.map { $0.pending.count }, notify: [])
    }
}

/// Every Jarvis room by name, so a link (pldev://section/jarvis/<room>) can land on it.
enum JarvisRoom: String, CaseIterable, Identifiable {
    // every room the PC's Jarvis window has (his ask 12-03: "the pl dev Jarvis app should have all the same controls and buttons as the pc version")
    case today, approvals, ask, board, buttons, notes, activity, standing, inbox, tasks, curate
    var id: String { rawValue }
    var title: String { self == .ask ? "Call" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }   // the call room: one name on PC and phone (was "Ask")
}

/// The board's calls. A failure to connect is said as what it most likely is: the PC asleep or Tailscale off.
@MainActor enum Jarvis {
    struct Quarter: Decodable, Identifiable { let key: String; let label: String; let score: Int; let note: String?; var id: String { key } }
    struct Standing: Decodable { let total: Int; let verdict: String?; let quarters: [Quarter] }
    struct Brief: Decodable {
        struct Next: Decodable { let text: String? }
        struct Inbox: Decodable { let open: Int?; let titles: [String]?; let items: [Item]?
            struct Item: Decodable, Hashable { let title: String; let body: String? } }
        let standing: Standing; let next: Next?; let inbox: Inbox?
    }
    struct Approval: Decodable, Identifiable { let id: String; let description: String; let text: String?; let accept_label: String?; let reject_label: String?; let created_at: String? }
    struct Approvals: Decodable { let pending: [Approval] }
    struct Owed: Decodable, Identifiable { let notion_page_id: String; let title: String; let project: String?; let notes: String?; var id: String { notion_page_id } }
    struct Tasks: Decodable { let tasks: [Owed] }
    struct Week: Decodable { struct Top: Decodable { let name: String }; let came_in: Int; let filed: Int; let stuck: Int?; let most_linked: Top? }
    struct Answer: Decodable { let ok: Bool?; let text: String?; let error: String? }

    static let unreachable = "Psyclaupse is unreachable: the PC is asleep or Tailscale is off. Pull to try again."

    static func raw(_ plan: RequestPlan, model: AppModel, timeout: TimeInterval = 20, store: Bool = true) async throws -> Data {
        guard let http = model.http else { throw PlainError(message: "The board is not in your config.") }
        do { return try await http.send(plan, timeout: timeout, cache: plan.method == "GET" && store) }
        catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()   // a view that left mid-read: not "unreachable"
            case .timedOut: throw PlainError(message: "The board took too long to answer. It may be busy: pull to try again.")
            case .notConnectedToInternet, .dataNotAllowed: throw PlainError(message: "This phone has no connection.")
            default: throw PlainError(message: unreachable)
            }
        }
    }
    static func get<T: Decodable>(_ path: String, _ type: T.Type, model: AppModel) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await raw(RequestPlan(origin: "board", path: path), model: model))
    }
    static func post<T: Decodable>(_ path: String, _ body: [String: String], _ type: T.Type, model: AppModel, timeout: TimeInterval = 20) async throws -> T {
        let plan = RequestPlan(origin: "board", method: "POST", path: path, headers: ["Content-Type": "application/json"],
                               body: try JSONSerialization.data(withJSONObject: body))
        return try JSONDecoder().decode(T.self, from: try await raw(plan, model: model, timeout: timeout))
    }
}

struct JarvisHome: View {
    @MainActor static var start: JarvisRoom = .today
    let model: AppModel
    @State private var room: JarvisRoom = JarvisHome.start
    @State private var mindTab: MindTab = .buttons   // ControlButtons asks for .board after a start; that moves the room
    @State private var waiting: Int?
    @State private var queueUnread = false               // the board's queue did not answer: the count is not known
    @State private var pc: Jarvis.PC = .unknown          // one cheap ping, retried once: down only after two misses in a row
    @State private var watch = Jarvis.PCWatch()
    /// The PC's state first (down and paused are said as that, never as "nothing waits"), then what waits.
    private var status: String {
        if pc == .down { return " The PC is not answering: two checks in a row failed. It is asleep, or Tailscale is off." }
        let pause = pc == .paused ? " The PC is paused (Game Mode)." : ""
        guard let n = waiting else { return pause }
        if queueUnread { return pause + " The board or the console did not answer for what waits, so the count may be short." }   // a failed read is never "nothing waits"
        return pause + (n == 0 ? " Nothing waits for you." : " \(n) \(n == 1 ? "thing waits" : "things wait") for you.")
    }
    private var pcUp: Bool? { pc == .unknown ? nil : pc != .down }
    @State private var showPerformance = false
    @State private var showHands = false                 // the Hands sensor page (S368): the phone reads the hands for the PC
    @State private var link = PsyLink()                  // the one line to Claude: crown, NOW, Vision mode, Ask and Activity read it
    @State private var vision = false
    @Namespace private var glass

    var body: some View {
        Group {
            switch room {
            case .today: VStack(spacing: 0) {
                JarvisJobsLine(model: model) { withAnimation(.snappy) { room = .board } }
                // the Ultron pass (his ask 12-20): the PC's rings and modes, what was said last, the Town, then what changed
                MindToday(model: model, top: AnyView(VStack(spacing: 12) {
                    PsyNow(link: link, open: { vision = true }) { withAnimation(.snappy) { room = .approvals } }
                    JarvisSystem(model: model, pcUp: pcUp, performance: { showPerformance = true }) { r in withAnimation(.snappy) { room = r } }
                    JarvisMeters(model: model, pcUp: pcUp) { showPerformance = true }
                    JarvisFeed(model: model) { r in withAnimation(.snappy) { room = r } }
                    JarvisTownStrip(model: model)
                }))
            }
            case .board: ControlBoard(model: model)
            case .buttons: ControlButtons(model: model, tab: $mindTab)
            case .notes: JarvisNotes(model: model)
            case .standing: JarvisStanding(model: model)
            case .inbox: JarvisInbox(model: model)
            case .approvals: JarvisApprovals(model: model)
            case .activity: PsyActivity(model: model, link: link) { withAnimation(.snappy) { room = .ask } }
            case .ask: JarvisAskRoom(model: model, link: link) { withAnimation(.snappy) { room = .approvals } }   // Claude through the call session; the House room's chat (the Oracle and the brains) when that window is closed
            case .tasks: JarvisTasks(model: model)
            case .curate: JarvisCurate(model: model) { withAnimation(.snappy) { room = .today } }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                // nine rooms do not fit a segmented control: one scrolling row, 44 pt each, what waits counted on Approvals
                // Liquid Glass (his ask 12-03): one glass strip, the chosen room a tinted glass capsule that morphs between tabs.
                // The row scrolls to the chosen room by id when the room changes and again after it loads (see .task below).
                ScrollViewReader { bar in
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 4) {
                            ForEach(JarvisRoom.allCases) { r in
                                SwiftUI.Button { withAnimation(.snappy) { room = r } } label: {
                                    Text(r == .approvals && (waiting ?? 0) > 0 ? "Approvals · \(waiting!)" : r.title)
                                        .font(Font.pl(.subheadline, weight: room == r ? .semibold : .regular))
                                        .foregroundStyle(room == r ? .primary : .secondary)
                                        .padding(.horizontal, 14).frame(minHeight: PLMetric.touch)
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .glassEffect(room == r ? .regular.tint(PLOS.reactor.opacity(0.22)).interactive() : .identity, in: Capsule())   // the chosen room lit in the reactor tint (his "More Jarvis", 12-03)
                                .glassEffectID(r == room ? "on" : r.rawValue, in: glass)
                                .accessibilityAddTraits(room == r ? .isSelected : [])
                                .id(r)
                            }
                        }
                        .padding(4)
                        .scrollTargetLayout()
                    }
                    .glassEffect(.regular, in: Capsule())
                    .padding(.horizontal)
                }
                // keep his tab in view (his 12-03, second report: on Standing the row sat back at Today). scrollPosition(id:) could
                // not see the tabs through the glass container, so the bar scrolls to the tab by id, again once the room has loaded
                .task(id: room) {
                    for wait in [0, 350, 1200] {
                        try? await Task.sleep(for: .milliseconds(wait))
                        withAnimation(.snappy) { bar.scrollTo(room, anchor: .center) }
                    }
                }
                }
                // the greeting and one line of system state, as the phone Jarvis builds open (NEURO ZX, Jarvis LNX; 12-03)
                if room == .today {
                    // his name in his hand over the breathing orb (Ultron pass 12-20); a dead PC is said as that, never as "nothing waits"
                    JarvisCrown(line: greeting + status, down: pc == .down, link: link) { vision = true }.padding(.horizontal).padding(.bottom, 4)
                }
            }.padding(.top, 6)
        }
        .onChange(of: mindTab) { _, t in if t == .board { room = .board; mindTab = .buttons } }
        .task {   // the count on Approvals and the greeting line, every 30 s while Jarvis is open
            var first = JarvisHome.start == .today   // a deep link chose the room: leave it
            while !Task.isCancelled {
                let read = await Control.waiting(model: model)
                let items = read ?? []
                let queue = await Jarvis.queueRows(model: model)   // held outputs and keep-or-cut asks wait on him too
                waiting = items.count + (queue?.count ?? 0); queueUnread = queue == nil || read == nil
                if first {   // 12-06 his ask: Jarvis opens on a task that moves you forward; what waits first, then what is owed, else Today
                    first = false
                    if !items.isEmpty { room = .approvals }
                    else if let owed = try? await Jarvis.get("api/tasks", Jarvis.Tasks.self, model: model).tasks, !owed.isEmpty { room = .tasks }
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task { while !Task.isCancelled { pc = await watch.check(model: model); try? await Task.sleep(for: .seconds(15)) } }
        .task { while !Task.isCancelled { await link.refresh(model: model); try? await Task.sleep(for: .seconds(link.waiting ? 2 : 4)) } }
        .onDisappear { if !vision { link.leave() } }
        .fullScreenCover(isPresented: $vision) { PsyVision(model: model, link: link) { r in withAnimation(.snappy) { room = r } } }
        .sensoryFeedback(PLHaptic.select, trigger: room)
        .navigationDestination(isPresented: $showPerformance) { ScrollView { PerformancePage(model: model) }.navigationTitle("Performance") }
        .navigationDestination(isPresented: $showHands) { PsyHandsPage(model: model) }
        .navigationTitle("Psyclaupse")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Hands sensor", systemImage: "hand.raised") { showHands = true }
                    Button("Set up again", systemImage: "arrow.counterclockwise") { UserDefaults.standard.set(false, forKey: "pldev.setup.done") }
                } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: PLMetric.touch) }
                .accessibilityLabel("Psyclaupse options")
            }
        }
    }
}

// MARK: Standing: the score, its four parts, the one thing to do next, and the week under the map

extension JarvisHome {
    var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        let name = (UserDefaults.standard.string(forKey: "pldev.name") ?? "").trimmingCharacters(in: .whitespaces)
        let part = h < 5 ? "Still up" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
        return part + (name.isEmpty ? "." : ", \(name).")
    }
}

/// What the house is spending, the Phonebox way (video "7 Free AI Tools", 12-03): plan week and 5-hour use with where the
/// week is heading, the Console credit with how long it lasts at this week's rate, and the live Claude sessions. All read
/// from PL Call's `pcstats` (the PC's own records, nothing estimated but the two forecasts, which say they are forecasts).
/// Tapping opens Performance, where every number has its source.
struct JarvisMeters: View {
    let model: AppModel
    let pcUp: Bool?
    var performance: () -> Void
    private struct Reply: Decodable { let claude: PerformancePage.ClaudeUse?; let sessions: Int? }
    @State private var r: Reply?
    @State private var slow = false

    var body: some View {
        SwiftUI.Button(action: performance) {
            VStack(alignment: .leading, spacing: 3) {
                if let r {
                    if let w = r.claude?.week, let pct = w.pct { line("Plan week \(Int(pct))%", pace(pct, w.resets)) }
                    if let f = r.claude?.five, let pct = f.pct { line("5-hour \(Int(pct))%", nil) }
                    if let c = r.claude?.console, let left = c.credit_left { line(String(format: "Console $%.2f left", left), lasts(left, c.spent_7d, c.expires)) }
                    if let n = r.sessions { line("\(n) Claude \(n == 1 ? "session" : "sessions") live", nil) }
                } else if pcUp == false {
                    Text("Usage is read from the PC; it will show when the PC answers.").foregroundStyle(.secondary)
                } else if slow {
                    Text("Usage is slow to read. The PC is up; it will show when the read finishes.").foregroundStyle(.secondary)
                } else { ProgressView().controlSize(.small) }
            }
            .font(Font.pl(.caption, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .hudFrame()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Performance")
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(60)) } }
    }

    private func line(_ a: String, _ b: String?) -> some View {
        HStack(spacing: 6) { Text(a); if let b { Text("· " + b).foregroundStyle(.secondary) } }.lineLimit(1).minimumScaleFactor(0.8)
    }

    private func load() async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil else { slow = true; return }
        do {
            let d = try await http.send(RequestPlan(origin: "call", path: "pcstats"), extraHeaders: ["X-Call-Key": key], timeout: 25, cache: false)
            r = try JSONDecoder().decode(Reply.self, from: d); slow = false
        } catch { slow = true }   // a slow or failed stats read says nothing about whether the PC is up: the ping says that
    }

    /// Where the week lands at this pace: used so far over the share of the week gone (forecast, said as one).
    private func pace(_ pct: Double, _ resets: String?) -> String? {
        let frac = ISO8601DateFormatter(); frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let resets, let end = frac.date(from: resets) ?? ISO8601DateFormatter().date(from: resets) else { return nil }
        let gone = 1 - end.timeIntervalSinceNow / (7 * 86400)
        guard gone > 0.05, gone <= 1 else { return nil }
        return "on pace for \(Int(min(pct / gone, 999)))% by reset"
    }

    /// How long the credit lasts at this week's spend, or that it outlasts its expiry.
    private func lasts(_ left: Double, _ spent7: Double?, _ expires: String?) -> String? {
        let exp = expires.flatMap { ISO8601DateFormatter().date(from: $0) }
        guard let spent7, spent7 > 0 else { return exp.map { "expires " + $0.formatted(.dateTime.month(.abbreviated).day()) } }
        let days = left / (spent7 / 7)
        if let exp, Date.now.addingTimeInterval(days * 86400) > exp { return "outlasts its \(exp.formatted(.dateTime.month(.abbreviated).day())) expiry at this rate" }
        return "about \(Int(days)) days at this week's rate"
    }
}

struct JarvisStanding: View {
    let model: AppModel
    var body: some View {
        Loaded(load: { () async throws -> (Jarvis.Brief, Jarvis.Week?) in
            (try await Jarvis.get("api/brief", Jarvis.Brief.self, model: model), try? await Jarvis.get("api/week", Jarvis.Week.self, model: model))
        }) { pair, _ in
            let (b, w) = pair
            List {
                Section {
                    PLBigTile(number: "\(b.standing.total)", label: b.standing.verdict ?? "The Standing, of 100", tint: tone(Double(b.standing.total) / 100)) {
                        Image(systemName: "gauge.with.dots.needle.67percent").font(Font.pl(.title))
                    }
                }.listRowBackground(OSRowBackground())
                if let next = b.next?.text, !next.isEmpty {
                    HUDSection("Do next") { Text(next).font(Font.pl(.body)) }
                }
                HUDSection("The four parts") {
                    ForEach(b.standing.quarters) { q in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack { Text(q.label).font(Font.pl(.headline)); Spacer(); Text("\(q.score) of 25").monospacedDigit().foregroundStyle(.secondary) }
                            if let n = q.note { Text(n).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                        }
                        .plBar(Double(q.score), of: 25, tint: tone(Double(q.score) / 25))
                    }
                }
                if let w {
                    HUDSection("This week") {
                        LabeledContent("Came in", value: "\(w.came_in)")
                        LabeledContent("Filed by the board", value: "\(w.filed)")
                        LabeledContent("Waiting in the inbox", value: w.stuck.map(String.init) ?? "—")
                        if let top = w.most_linked { LabeledContent("Most linked", value: top.name) }
                    }
                }
            }
        }
    }
    /// A status is never colour alone: every bar carries its number beside it.
    private func tone(_ f: Double) -> Color { f >= 0.85 ? PLOS.ok : f >= 0.5 ? .accentColor : PLOS.warn }
}

// MARK: Inbox: what the board escalated to a session

struct JarvisInbox: View {
    let model: AppModel
    var body: some View {
        Loaded(load: { try await Jarvis.get("api/brief", Jarvis.Brief.self, model: model).inbox }) { inbox, _ in
            List {
                JarvisGive(model: model)
                // each escalation opens its whole entry (his 12-03: titles cut short that led nowhere)
                let items = inbox?.items ?? (inbox?.titles ?? []).map { .init(title: $0, body: nil) }
                if items.isEmpty { ContentUnavailableView("Nothing escalated", systemImage: "tray", description: Text("When the board needs a session's judgement, it lands here. A session reads and clears it.")) }
                ForEach(items, id: \.self) { it in
                    NavigationLink {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(it.title).font(Font.pl(.headline))
                                Text(LocalizedStringKey(it.body ?? "The board sent only the title. The whole entry is in for-claude.md on the PC."))
                                    .font(Font.pl(.body)).textSelection(.enabled)
                                Text("A session reads this at its next open and clears it.").font(Font.pl(.caption)).foregroundStyle(.secondary)
                            }.padding()
                        }.navigationTitle("Inbox")
                    } label: { Text(it.title).font(Font.pl(.subheadline)).lineLimit(3) }
                }
            }
        }
    }
}

// MARK: Approvals: his tap. Swipe left approves, right rejects; both ask first, since an approval can deploy or send.

struct JarvisApprovals: View {
    let model: AppModel
    @State private var asking: (Jarvis.Approval, String)?
    @State private var result: String?
    @State private var tick = 0
    var body: some View {
        Loaded(load: { try await Jarvis.get("api/approvals", Jarvis.Approvals.self, model: model).pending }) { items, reload in
            List {
                // everything that waits for his tap, in one place (his ask 12-03: "approvals is not working"): Claude's
                // allow/deny cards from the PC, the Control Room's cards, then the board's own approvals
                ClaudeAsks(model: model)
                ControlWaiting(model: model)
                JarvisQueueRows(model: model)
                if items.isEmpty { HUDSection("The board") { Text("Nothing from the board waits for you.").font(Font.pl(.caption)).foregroundStyle(.secondary) } }
                ResultLine(text: result)
                ForEach(items) { a in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.description).font(Font.pl(.headline))
                        if let t = a.text, !t.isEmpty { Text(t).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(4) }
                        if let c = a.created_at { Ago(text: c).font(Font.pl(.caption2)).foregroundStyle(.secondary) }
                        HStack {   // visible 44 pt targets: a swipe is not the only way to answer (his phone, 12-21)
                            SwiftUI.Button { asking = (a, "accept") } label: { Label(a.accept_label ?? "Approve", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }.buttonStyle(.borderedProminent).tint(PLOS.ok)
                            SwiftUI.Button { asking = (a, "reject") } label: { Label(a.reject_label ?? "Reject", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }.buttonStyle(.bordered)
                        }
                    }
                    .swipeActions(edge: .trailing) { Button(a.accept_label ?? "Approve") { asking = (a, "accept") }.tint(PLOS.ok) }
                    .swipeActions(edge: .leading) { Button(a.reject_label ?? "Reject") { asking = (a, "reject") }.tint(PLOS.danger) }
                }
            }
            .confirmationDialog(asking.map { $0.1 == "accept" ? "Approve: \($0.0.description)?" : "Reject: \($0.0.description)?" } ?? "",
                                isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
                if let pick = asking {
                    let (a, d) = pick
                    Button(d == "accept" ? (a.accept_label ?? "Approve") : (a.reject_label ?? "Reject"), role: d == "reject" ? .destructive : nil) {
                        Task {
                            do { _ = try await Jarvis.post("api/approvals/decide", ["id": a.id, "decision": d], Jarvis.Answer.self, model: model, timeout: 60)
                                result = d == "accept" ? "Approved." : "Rejected."; tick += 1 }
                            catch { result = "Not sent. \(plainSentence(error))" }
                            await reload()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sensoryFeedback(PLHaptic.commit, trigger: tick)
        }
    }
}

/// The Control Room cards that wait for his tap (a paid or publishing job), with Approve and Cancel.
struct ControlWaiting: View {
    let model: AppModel
    @State private var cards: [Control.Waiting] = []
    @State private var note: String?
    @State private var busy = false
    @State private var asking: Control.Waiting?   // the approve confirm: cost and scope first, never a one-tap spend
    var body: some View {
        HUDSection("Control Room") {
            if cards.isEmpty { Text(note ?? "No job waits for you.").font(Font.pl(.caption)).foregroundStyle(.secondary) }
            ForEach(cards, id: \.id) { c in
                VStack(alignment: .leading, spacing: 6) {
                    Text(c.words).font(Font.pl(.headline))
                    HStack {
                        SwiftUI.Button { asking = c } label: { Label("Approve", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }.buttonStyle(.borderedProminent)
                        SwiftUI.Button { tap(c, false) } label: { Label("Cancel", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }.buttonStyle(.bordered)
                    }.disabled(busy)
                }.padding(.vertical, 4)
            }
            if !cards.isEmpty, let note { Text(note).font(Font.pl(.caption)).foregroundStyle(.secondary) }
        }
        .confirmationDialog(asking.map { "Approve: \($0.words)?" } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
            if let c = asking { SwiftUI.Button("Approve") { tap(c, true) } }
            SwiftUI.Button("Cancel", role: .cancel) {}
        } message: { if let c = asking { Text(c.scope) } }
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(15)) } }
        .sensoryFeedback(.success, trigger: note)
    }
    private func load() async {
        do {
            let runs = try await Control.get("api/pldev/runs", Control.Runs.self, model: model).runs.filter { $0.state == "needs_you" }
            let buttons = (try? await Control.get("api/pldev/runs/buttons", Control.Buttons.self, model: model).buttons) ?? []
            cards = runs.map { r in
                let scope = buttons.first { $0.id == r.button }.map { Control.scope($0, question: r.input) } ?? "Cost and reach not read: the console did not list this button. Cancel unless you know what it does."
                return Control.Waiting(id: r.id, kind: "run", words: r.label + ": " + (r.proof ?? "waits for you"), scope: scope)
            }
            if cards.isEmpty { note = nil }
        }
        catch { note = "The Control Room could not be read: the console did not answer." }
    }
    private func tap(_ c: Control.Waiting, _ allow: Bool) {
        busy = true
        Task { let problem = await Control.answer(c.id, kind: "run", allow: allow, model: model)
               note = problem ?? (allow ? "Approved." : "Cancelled."); busy = false; await load() }
    }
}

// MARK: Tasks: what is owed by his hands; swipe left marks it done

struct JarvisTasks: View {
    let model: AppModel
    @State private var result: String?
    @State private var tick = 0
    @State private var closing: [String: Task<Void, Never>] = [:]   // a Done waits 5 seconds so Undo can take it back; the board hears of it only after that
    var body: some View {
        Loaded(load: { try await Jarvis.get("api/tasks", Jarvis.Tasks.self, model: model).tasks }) { tasks, reload in
            List {
                if tasks.isEmpty { ContentUnavailableView("Nothing owed", systemImage: "checklist", description: Text("Tasks for your hands land here from Notion.")) }
                ResultLine(text: result)
                ForEach(tasks) { t in
                    if closing[t.id] != nil {
                        HStack {
                            Text("Marked done: \(t.title)").font(Font.pl(.footnote)).foregroundStyle(.secondary)
                            Spacer()
                            SwiftUI.Button("Undo") { closing.removeValue(forKey: t.id)?.cancel() }.frame(minHeight: PLMetric.touch)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack { Text(t.title).font(Font.pl(.headline)); Spacer(); if let p = t.project { PLChip(word: p) } }
                            if let n = t.notes, !n.isEmpty { Text(n).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(3) }
                            SwiftUI.Button { finish(t, reload: reload) } label: { Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }
                                .buttonStyle(.borderedProminent).tint(PLOS.ok)
                        }
                        .swipeActions(edge: .trailing) { Button("Done") { finish(t, reload: reload) }.tint(PLOS.ok) }
                    }
                }
            }
            .sensoryFeedback(PLHaptic.success, trigger: tick)
            .onDisappear { closing.values.forEach { $0.cancel() } }   // leaving the room during the hold sends nothing: the row stays open to tap again
        }
    }

    private func finish(_ t: Jarvis.Owed, reload: @escaping () async -> Void) {
        closing[t.id] = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            do { _ = try await Jarvis.post("api/tasks/complete", ["task_id": t.id], Jarvis.Answer.self, model: model); result = "Done."; tick += 1 }
            catch { result = "Not saved. \(plainSentence(error))" }
            closing[t.id] = nil
            await reload()
        }
    }
}
