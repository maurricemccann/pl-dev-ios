import SwiftUI
import AVFoundation
import UserNotifications

/// Jarvis: the PC board (jarvis-os, the V.A.U.L.T.) in his pocket, over the "board" address in his config (his ask 12-02, S361:
/// "a Jarvis OS app and tile for PL DEV ... the phone version that gets connected over Tailscale"). Five rooms: the Standing,
/// the inbox the board escalates, approvals (his tap), Ask (typed or held to talk), and his tasks. No key: the board is keyless
/// on his own network by his ruling; the address arrives from the config, never from this public repo.
@MainActor enum JarvisSection: PLSection {
    static let manifest = SectionManifest(id: "jarvis", title: "Jarvis", symbol: "waveform.circle", needsKeys: [], needsOrigins: ["board"])
    static func makeRoot(model: AppModel) -> AnyView { AnyView(JarvisView(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }   // the board already pushes through pl-cron
    static func handle(link: DeepLink, model: AppModel) -> Bool {
        if case .section(_, let path, _) = link, let first = path.first, let room = JarvisRoom(rawValue: first) { JarvisView.start = room }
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
    case standing, inbox, approvals, ask, tasks
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// The board's calls. A failure to connect is said as what it most likely is: the PC asleep or Tailscale off.
@MainActor enum Jarvis {
    struct Quarter: Decodable, Identifiable { let key: String; let label: String; let score: Int; let note: String?; var id: String { key } }
    struct Standing: Decodable { let total: Int; let verdict: String?; let quarters: [Quarter] }
    struct Brief: Decodable {
        struct Next: Decodable { let text: String? }
        struct Inbox: Decodable { let open: Int?; let titles: [String]? }
        let standing: Standing; let next: Next?; let inbox: Inbox?
    }
    struct Approval: Decodable, Identifiable { let id: String; let description: String; let text: String?; let accept_label: String?; let reject_label: String?; let created_at: String? }
    struct Approvals: Decodable { let pending: [Approval] }
    struct Owed: Decodable, Identifiable { let notion_page_id: String; let title: String; let project: String?; let notes: String?; var id: String { notion_page_id } }
    struct Tasks: Decodable { let tasks: [Owed] }
    struct Week: Decodable { struct Top: Decodable { let name: String }; let came_in: Int; let filed: Int; let stuck: Int?; let most_linked: Top? }
    struct Answer: Decodable { let ok: Bool?; let text: String?; let error: String? }

    static let unreachable = "Jarvis is unreachable: the PC is asleep or Tailscale is off. Pull to try again."

    static func raw(_ plan: RequestPlan, model: AppModel, timeout: TimeInterval = 20) async throws -> Data {
        guard let http = model.http else { throw PlainError(message: "The board is not in your config.") }
        do { return try await http.send(plan, timeout: timeout, cache: plan.method == "GET") }
        catch let e as URLError { _ = e; throw PlainError(message: unreachable) }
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

struct JarvisView: View {
    @MainActor static var start: JarvisRoom = .standing
    let model: AppModel
    @State private var room: JarvisRoom = JarvisView.start

    var body: some View {
        Group {
            switch room {
            case .standing: JarvisStanding(model: model)
            case .inbox: JarvisInbox(model: model)
            case .approvals: JarvisApprovals(model: model)
            case .ask: JarvisAsk(model: model)
            case .tasks: JarvisTasks(model: model)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Room", selection: $room) { ForEach(JarvisRoom.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6).background(.bar)
        }
        .sensoryFeedback(PLHaptic.select, trigger: room)
        .navigationTitle("Jarvis")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Standing: the score, its four parts, the one thing to do next, and the week under the map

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
                    Section("Do next") { Text(next).font(Font.pl(.body)) }
                }
                Section("The four parts") {
                    ForEach(b.standing.quarters) { q in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack { Text(q.label).font(Font.pl(.headline)); Spacer(); Text("\(q.score) of 25").monospacedDigit().foregroundStyle(.secondary) }
                            if let n = q.note { Text(n).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                        }
                        .plBar(Double(q.score), of: 25, tint: tone(Double(q.score) / 25))
                    }
                }
                if let w {
                    Section("This week") {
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
                let titles = inbox?.titles ?? []
                if titles.isEmpty { ContentUnavailableView("Nothing escalated", systemImage: "tray", description: Text("When the board needs a session's judgement, it lands here.")) }
                ForEach(titles, id: \.self) { Text($0).font(Font.pl(.subheadline)) }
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
                if items.isEmpty { ContentUnavailableView("Nothing waiting", systemImage: "checkmark.seal", description: Text("When the board needs your yes, it waits here.")) }
                ResultLine(text: result)
                ForEach(items) { a in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.description).font(Font.pl(.headline))
                        if let t = a.text, !t.isEmpty { Text(t).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(4) }
                        if let c = a.created_at { Ago(text: c).font(Font.pl(.caption2)).foregroundStyle(.secondary) }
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

// MARK: Ask: typed, or held to talk (the PC's whisper hears it); the answer can be heard back in the board's voice

struct JarvisAsk: View {
    let model: AppModel
    @State private var prompt = ""
    @State private var turns: [(String, String)] = []
    @State private var busy = false
    @State private var note: String?
    @State private var recorder = PracticeRecorder()
    @State private var player: AVAudioPlayer?

    var body: some View {
        List {
            if turns.isEmpty { ContentUnavailableView("Ask the board", systemImage: "waveform", description: Text("It answers from the vault and the live Standing. Hold the mic to talk.")) }
            ForEach(Array(turns.enumerated()), id: \.offset) { _, t in
                VStack(alignment: .leading, spacing: 6) {
                    Text(t.0).font(Font.pl(.subheadline)).foregroundStyle(.secondary)
                    Text(t.1).font(Font.pl(.body)).plReading().textSelection(.enabled)
                }
                .contextMenu { Button("Hear it", systemImage: "speaker.wave.2") { Task { await speak(t.1) } } }
            }
            if busy { PLLoader().frame(maxWidth: .infinity) }
            ResultLine(text: note)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                TextField("Ask Jarvis", text: $prompt, axis: .vertical).lineLimit(1...4).onSubmit { Task { await ask() } }
                Image(systemName: recorder.recordingKey == nil ? "mic" : "mic.fill")
                    .font(.title2).frame(width: 44, height: 44).contentShape(Rectangle())
                    .foregroundStyle(recorder.recordingKey == nil ? Color.secondary : PLOS.danger)
                    .accessibilityLabel("Hold to talk")
                    .onLongPressGesture(minimumDuration: 0.2, maximumDistance: 60, perform: {}, onPressingChanged: { down in
                        Task { if down { note = await recorder.start("jarvis") } else { await hear() } }
                    })
                Button { Task { await ask() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    .frame(width: 44, height: 44).disabled(prompt.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                    .accessibilityLabel("Send")
            }
            .padding(.horizontal).padding(.vertical, 8).background(.bar)
        }
        .sensoryFeedback(PLHaptic.success, trigger: turns.count)
    }

    private func hear() async {
        guard let audio = recorder.stop() else { note = "Nothing was recorded."; return }
        busy = true; defer { busy = false }
        struct Heard: Decodable { let text: String?; let error: String? }
        do {
            let plan = RequestPlan(origin: "board", method: "POST", path: "api/stt", headers: ["Content-Type": "audio/mp4"], body: audio)
            let h = try JSONDecoder().decode(Heard.self, from: try await Jarvis.raw(plan, model: model, timeout: 120))
            recorder.discard()
            guard let t = h.text, !t.isEmpty else { note = "Not heard. \(h.error ?? "The PC could not make out the words.")"; return }
            prompt = t; await ask()
        } catch { note = "Not heard. \(plainSentence(error))" }   // the take is kept, so holding again retries it
    }

    private func ask() async {
        let q = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        busy = true; note = nil; defer { busy = false }
        do {
            let a = try await Jarvis.post("api/ask", ["prompt": q], Jarvis.Answer.self, model: model, timeout: 90)
            if let t = a.text, !t.isEmpty { turns.append((q, t)); prompt = "" } else { note = "No answer. \(a.error ?? "The board said nothing.")" }
        } catch { note = "No answer. \(plainSentence(error))" }
    }

    private func speak(_ text: String) async {
        do {
            let plan = RequestPlan(origin: "board", method: "POST", path: "api/tts", headers: ["Content-Type": "application/json"],
                                   body: try JSONSerialization.data(withJSONObject: ["text": text]))
            let wav = try await Jarvis.raw(plan, model: model, timeout: 90)
            try PLAudio.speaking(); player = try AVAudioPlayer(data: wav); player?.play()
        } catch { note = "Not played. \(plainSentence(error))" }
    }
}

// MARK: Tasks: what is owed by his hands; swipe left marks it done

struct JarvisTasks: View {
    let model: AppModel
    @State private var result: String?
    @State private var tick = 0
    var body: some View {
        Loaded(load: { try await Jarvis.get("api/tasks", Jarvis.Tasks.self, model: model).tasks }) { tasks, reload in
            List {
                if tasks.isEmpty { ContentUnavailableView("Nothing owed", systemImage: "checklist", description: Text("Tasks for your hands land here from Notion.")) }
                ResultLine(text: result)
                ForEach(tasks) { t in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Text(t.title).font(Font.pl(.headline)); Spacer(); if let p = t.project { PLChip(word: p) } }
                        if let n = t.notes, !n.isEmpty { Text(n).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(3) }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Done") {
                            Task {
                                do { _ = try await Jarvis.post("api/tasks/complete", ["task_id": t.id], Jarvis.Answer.self, model: model); result = "Done."; tick += 1 }
                                catch { result = "Not saved. \(plainSentence(error))" }
                                await reload()
                            }
                        }.tint(PLOS.ok)
                    }
                }
            }
            .sensoryFeedback(PLHaptic.success, trigger: tick)
        }
    }
}
