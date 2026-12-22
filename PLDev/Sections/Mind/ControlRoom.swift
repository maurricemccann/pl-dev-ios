import SwiftUI
import ActivityKit

/// The Control Room (his picks 12-03, S361): buttons that start known jobs, and one board of everything running.
/// Every call goes to the console with the PL DEV key; the server runs its own jobs, the PC claims its cards.
/// Only the buttons the console lists can run. Spec: vault Plans/SPEC — THE CONTROL ROOM (S361).md
@MainActor enum Control {
    struct Button: Decodable, Identifiable, Hashable {
        let id: String; let label: String; let group: String; let place: String
        let makes: String; let reader: String; let input: String?; let asks: Bool?; let cost: String?
        let touches: String?; let wont: String?; let last: String?
        enum CodingKeys: String, CodingKey { case id, label, group, place = "where", makes, reader, input, asks, cost, touches, wont, last }
        /// Started in the last 30 days. A quiet button fades (evaporation, his pick 12-03); it still works.
        var quiet: Bool {
            guard let last, let d = ISO8601DateFormatter().date(from: last) else { return true }
            return Date().timeIntervalSince(d) > 30 * 86400
        }
    }
    struct Buttons: Decodable { let buttons: [Button] }
    struct Run: Decodable, Identifiable, Hashable {
        let id: String; let button: String; let label: String; let state: String; let where_: String
        let created: String; let finished: String?; let proof: String?; let output: String?
        let args: String?
        /// the question he typed, if any (args is the stored JSON)
        var input: String? { args.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }?["input"] as? String }
    }
    struct Runs: Decodable { let runs: [Run] }
    /// Every scheduled routine, from its real run record (the routine list, his pick 12-03).
    struct Routines: Decodable {
        struct Job: Decodable, Hashable { let job: String; let runs: Int; let last: String; let result: String?; let source: String?; let button: String?; let purpose: String?; let wont: String? }
        struct Timed: Decodable, Hashable { let name: String; let next: String; let last: String; let result: String; let runs: String?; let purpose: String? }
        struct Flow: Decodable, Hashable { let name: String; let last: String; let next: String; let saved: String?; let purpose: String?; let wont: String? }
        struct Beat: Decodable { let pc_loop: String?; let pc_list: String?; let mind_sync: String?; let server: String? }
        struct PC: Decodable { let at: String; let tasks: [Timed]; let flows: [Flow] }
        let server: [Job]; let pc: PC?; let heartbeat: Beat?
    }
    struct One: Decodable { let run: Run }

    /// The approve card's words: where it runs, what it touches, what it will not do, the price, and that a yes covers
    /// this one action only (NuOrb's card, his pick 12-03).
    static func scope(_ b: Button, question: String? = nil) -> String {
        var l = [(b.place == "pc" ? "Runs on the PC" : "Runs on the server") + "."]
        if let t = b.touches { l.append("Touches: " + t + ".") }
        if let w = b.wont { l.append("Will not: " + w + ".") }
        if let q = question, !q.isEmpty { l.append("Question: " + q) }
        l.append(b.cost.map { "Costs " + $0 + ", from the Console credit." } ?? "Free.")
        l.append("A yes covers this one action only.")
        return l.joined(separator: "\n")
    }

    /// His tap on a card that waits for him: this one card runs, nothing else.
    static func approve(_ id: String, model: AppModel) async -> String? {
        guard let http = model.http else { return "The console is not in your config yet." }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["id": id])
            let d = try await http.send(RequestPlan(origin: "console", method: "POST", path: "api/pldev/runs/approve", headers: ["content-type": "application/json"], body: body), idempotent: false, timeout: 20)
            let r = try JSONDecoder().decode(Started.self, from: d)
            return r.ok ? nil : (r.error ?? "The console refused it.")
        } catch { return "Could not reach the console: \(error.localizedDescription)" }
    }
    struct Started: Decodable { let ok: Bool; let id: String?; let error: String?; let state: String? }

    /// Stop a card. The console says "cancelled" only once nothing of it is left running.
    static func cancel(_ id: String, model: AppModel) async -> String? {
        guard let http = model.http else { return "The console is not in your config yet." }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["id": id])
            let d = try await http.send(RequestPlan(origin: "console", method: "POST", path: "api/pldev/runs/cancel", headers: ["content-type": "application/json"], body: body), idempotent: false, timeout: 20)
            let r = try JSONDecoder().decode(Started.self, from: d)
            return r.ok ? nil : (r.error ?? "The console refused it.")
        } catch { return "Could not reach the console: \(error.localizedDescription)" }
    }

    /// "Started 12 min ago", and for a card finished over a day ago, "Stale: from Dec 2" (every card says its age; MAPS idea, his pick 12-03).
    static func age(_ r: Run) -> String {
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let made = try? iso.parse(r.created) else { return "" }
        let ended = r.finished.flatMap { try? iso.parse($0) }
        let rel = RelativeDateTimeFormatter(); rel.unitsStyle = .short
        if let ended, Date().timeIntervalSince(ended) > 86_400 { return "Stale: from " + ended.formatted(date: .abbreviated, time: .shortened) }
        if let ended { return "Finished " + rel.localizedString(for: ended, relativeTo: Date()) }
        return "Started " + rel.localizedString(for: made, relativeTo: Date())
    }

    static func get<T: Decodable>(_ path: String, _ type: T.Type, query: [String: String] = [:], model: AppModel) async throws -> T {
        guard let http = model.http else { throw PlainError(message: "The console is not in your config yet.") }
        let d = try await http.send(RequestPlan(origin: "console", path: path, query: query), timeout: 20, cache: false)
        return try JSONDecoder().decode(T.self, from: d)
    }

    static func start(_ b: Button, input: String?, model: AppModel) async -> String? { await start(id: b.id, input: input, model: model) }

    static func start(id: String, input: String?, model: AppModel) async -> String? {
        guard let http = model.http else { return "The console is not in your config yet." }
        do {
            var obj: [String: String] = ["button": id]
            if let input { obj["input"] = input }
            let body = try JSONSerialization.data(withJSONObject: obj)
            // not idempotent: a retry would start the job twice
            let d = try await http.send(RequestPlan(origin: "console", method: "POST", path: "api/pldev/runs", headers: ["content-type": "application/json"], body: body), idempotent: false, timeout: 20)
            let r = try JSONDecoder().decode(Started.self, from: d)
            return r.ok ? nil : (r.error ?? "The console refused it.")
        } catch { return "Could not reach the console: \(error.localizedDescription)" }
    }

    /// The state in words (never colour alone) and its symbol.
    static func words(_ state: String, where w: String) -> (String, String) {
        switch state {
        case "queued": return (w == "pc" ? "Waiting for the PC" : "Queued", "clock")
        case "running": return ("Running", "gearshape.2")
        case "done": return ("Done", "checkmark.circle")
        case "needs_you": return ("Needs you", "hand.raised")
        case "cancelling": return ("Stopping: its current step is finishing", "stop.circle")
        case "cancelled": return ("Cancelled", "xmark.circle")
        default: return ("Failed", "exclamationmark.triangle")
        }
    }
}

struct ControlButtons: View {
    let model: AppModel
    @Binding var tab: MindTab
    @State private var buttons: [Control.Button] = []
    @State private var error: String?
    @State private var asking: Control.Button?
    @State private var note: String?
    @State private var confirming: Control.Button?

    var body: some View {
        List {
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) } }
            if let note { Section { Label(note, systemImage: "checkmark.circle") } }
            ForEach(groups, id: \.self) { g in
                Section(g) {
                    ForEach(buttons.filter { $0.group == g }) { b in
                        SwiftUI.Button { tap(b) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.label).font(.body)
                                Text("Makes \(b.makes). Read by \(b.reader).").font(.footnote).foregroundStyle(.secondary)
                                Text((b.place == "pc" ? "Runs on the PC" : "Runs on the server") + (b.cost.map { ". Costs \($0)" } ?? ". Free") + (b.quiet ? ". Not used in 30 days" : "")).font(.caption2).foregroundStyle(.tertiary)
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                            .opacity(b.quiet ? 0.55 : 1)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if buttons.isEmpty && error == nil { Section { ProgressView("Reading the buttons") } }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $asking) { b in ControlAsk(button: b) { text in await fire(b, text) } }
        .confirmationDialog(confirming.map { "\($0.label) costs \($0.cost ?? "")" } ?? "", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
            if let b = confirming { SwiftUI.Button("Start") { Task { await fire(b, nil) } } }
            SwiftUI.Button("Cancel", role: .cancel) { confirming = nil }
        } message: { if let b = confirming { Text(Control.scope(b)) } }
        .sensoryFeedback(PLHaptic.select, trigger: note)
    }

    private var groups: [String] { buttons.map(\.group).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    private func load() async {
        do { buttons = try await Control.get("api/pldev/runs/buttons", Control.Buttons.self, model: model).buttons; error = nil }
        catch { self.error = "The buttons could not be read: the console did not answer. Pull to try again." }
    }

    private func tap(_ b: Control.Button) {
        if b.input != nil { asking = b } else if b.cost != nil { confirming = b } else { Task { await fire(b, nil) } }
    }

    private func fire(_ b: Control.Button, _ text: String?) async {
        if let e = await Control.start(b, input: text, model: model) { error = e; note = nil; return }
        error = nil; note = "\(b.label) started. It is on the Board."
        tab = .board
    }
}

/// The text a button needs (the question for Ask). Cancel, swipe down, or Start: every way in has a way out.
struct ControlAsk: View {
    let button: Control.Button
    let send: (String) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section(button.input ?? "Text") {
                    TextField(button.input ?? "", text: $text, axis: .vertical).lineLimit(3...10)
                }
                HUDSection("Before you send") { Text("Makes \(button.makes).\n" + Control.scope(button)).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle(button.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SwiftUI.Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    SwiftUI.Button("Start") { busy = true; Task { await send(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() } }
                        .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Claude Code's open approve/deny cards, the same ones Psyclaupse shows, read from the PC call server with no call
/// running (his ask 12-03). Since 12-06 (his "you used AskUserQuestion and it didn't show in Jarvis") Claude's questions come
/// here too, with their options as buttons; a tap is typed into the question in the Claude window.
struct ClaudeAsks: View {
    let model: AppModel
    struct Ask: Identifiable { let id: String; let tool: String; let what: String; let detail: String?; var options: [String] = [] }
    @State private var asks: [Ask] = []
    @State private var note: String?
    @State private var busy = false

    var body: some View {
        Group {
            HUDSection("Claude asks") {
                if asks.isEmpty && note == nil { Text("Claude is not asking for anything.").font(.footnote).foregroundStyle(.secondary) }
                Group {
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    ForEach(asks.filter { !$0.options.isEmpty }) { a in   // a question: one button per option
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Claude asks").font(.headline)
                            Text(a.what).font(.subheadline)
                            ForEach(a.options, id: \.self) { o in
                                SwiftUI.Button { pick(a, o) } label: { Text(o).frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.bordered)
                            }
                        }.disabled(busy).padding(.vertical, 4)
                    }
                    ForEach(asks.filter { $0.options.isEmpty }) { a in
                        let danger = PsyLogic.consequence(a.what.isEmpty ? a.tool : a.what, a.detail ?? "")   // the exact command counts: a delete, a spend or a forced step is held 2 s, as on the PC
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.tool).font(.headline)
                            Text(a.what).font(.subheadline)
                            if let d = a.detail { Text(d).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(6).textSelection(.enabled) }
                            if let danger { PsyConsequence(line: danger) }
                            Text("A yes covers this one action only.").font(.caption2).foregroundStyle(.tertiary)
                            HStack {
                                if let danger {
                                    PsyHoldButton(title: "Approve", consequence: danger) { answer(a, allow: true) }
                                } else {
                                    SwiftUI.Button { answer(a, allow: true) } label: { Label("Approve", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 44) }
                                        .buttonStyle(.borderedProminent)
                                }
                                SwiftUI.Button { answer(a, allow: false) } label: { Label("Deny", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 44) }
                                    .buttonStyle(.bordered)
                            }.disabled(busy)
                        }.padding(.vertical, 4)
                    }
                }
            }
        }
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(5)) } }
        .sensoryFeedback(.success, trigger: note)
    }

    private var key: String? { model.config?.key("call").flatMap { $0.isEmpty ? nil : $0 } }

    private func load() async {
        // never silent (his "approvals is not working", 12-03): when the PC cannot be read, say so and how to fix it
        if key == nil || model.config?.origins["call"] == nil { note = "Claude's approvals need the call address and key in your config."; return }
        if let a = await Self.fetch(model: model) { asks = a; if note?.hasPrefix("Claude's approvals could not") == true { note = nil } }
        else { note = "Claude's approvals could not be read from the PC: is the PC awake and on Tailscale?" }
    }

    /// The open allow/deny cards; nil when the PC call server cannot be read (the list keeps what it had).
    static func fetch(model: AppModel) async -> [Ask]? {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil,
              let d = try? await http.send(RequestPlan(origin: "call", path: "rc/api/sessions/call/events", query: ["limit": "200"]), extraHeaders: ["X-Call-Key": key], timeout: 10, cache: false),
              let events = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["events"] as? [[String: Any]] else { return nil }
        let done = Set(events.filter { $0["type"] as? String == "permission_answered" }.compactMap { $0["requestId"] as? String })
        return events.compactMap { e in
            guard e["isBlockingControl"] as? Bool == true, let id = e["requestId"] as? String, !done.contains(id),
                  let p = e["permissionRequest"] as? [String: Any] else { return nil }
            let input = p["input"] as? [String: Any] ?? [:]
            let detail = (input["command"] as? String) ?? (input["file_path"] as? String) ?? (input["url"] as? String)
            let options = ((p["questions"] as? [[String: Any]])?.first?["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
            if id.hasPrefix("q-") && options.count < 2 { return nil }
            return Ask(id: id, tool: p["tool_name"] as? String ?? "A tool", what: p["description"] as? String ?? "", detail: detail, options: id.hasPrefix("q-") ? options : [])
        }
    }

    /// His pick on a question: the PC types it into the open question in the Claude window. False when it could not.
    static func choose(_ id: String, _ label: String, model: AppModel) async -> Bool {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty else { return false }
        let body = try? JSONSerialization.data(withJSONObject: ["request_id": id, "answers": [["options": [label]]]])
        guard let d = try? await http.send(RequestPlan(origin: "call", method: "POST", path: "rc/api/sessions/call/dialog", headers: ["content-type": "application/json"], body: body),
                                           idempotent: false, extraHeaders: ["X-Call-Key": key], timeout: 15),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return false }
        return j["typed"] as? Bool ?? true
    }

    private func pick(_ a: Ask, _ label: String) {
        busy = true
        Task {
            let typed = await Self.choose(a.id, label, model: model)
            note = typed ? "Answered: " + label : "Could not type it into the Claude window: answer it there."   // fail loud
            await load(); busy = false
        }
    }

    static func send(_ id: String, allow: Bool, model: AppModel) async -> Bool {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty else { return false }
        let body = try? JSONSerialization.data(withJSONObject: ["request_id": id, "decision": allow ? "allow" : "deny"])
        return (try? await http.send(RequestPlan(origin: "call", method: "POST", path: "rc/api/sessions/call/permission", headers: ["content-type": "application/json"], body: body),
                                     idempotent: false, extraHeaders: ["X-Call-Key": key], timeout: 15)) != nil
    }

    private func answer(_ a: Ask, allow: Bool) {
        busy = true
        Task {
            let sent = await Self.send(a.id, allow: allow, model: model)
            note = sent ? (allow ? "Approved: " : "Denied: ") + a.tool : "The PC did not answer: check the Claude window."
            await load(); busy = false
        }
    }
}

extension Control {
    struct Waiting { let id: String; let kind: String; let words: String; var scope = "" }   // kind: "run" or "ask"; scope: the cost and reach a run's approve shows first

    /// Everything that waits for his tap, Control Room cards first, in words.
    static func waiting(model: AppModel) async -> [Waiting]? {   // nil: the console did not answer, so "nothing waits" would be a lie
        async let runs = try? Control.get("api/pldev/runs", Control.Runs.self, model: model).runs
        async let asks = ClaudeAsks.fetch(model: model)
        let all = await runs, claudeAsks = (await asks) ?? []
        guard let all else { return nil }
        let cards = all.filter { $0.state == "needs_you" }.map { Waiting(id: $0.id, kind: "run", words: $0.label + ": " + ($0.proof ?? "waits for you")) }
        return cards + claudeAsks.filter { $0.options.isEmpty }.map { Waiting(id: $0.id, kind: "ask", words: "Claude wants " + $0.tool + ($0.what.isEmpty ? "" : ": " + $0.what)) }
    }

    /// His Lock Screen tap on one card: approve or cancel a Control Room card, allow or deny Claude's. Nil = done; else the problem.
    static func answer(_ id: String, kind: String, allow: Bool, model: AppModel) async -> String? {
        let problem: String?
        if kind == "run" {
            problem = allow ? await approve(id, model: model) : await cancel(id, model: model)
        } else {
            problem = await ClaudeAsks.send(id, allow: allow, model: model) ? nil : "The PC did not answer: check the Claude window."
        }
        if let items = await waiting(model: model) { await syncLive(items) }   // the card moves on to the next thing, or leaves
        return problem
    }

    /// The Lock Screen card: started when something waits, updated as the count moves, ended when nothing waits.
    /// shortcut: starts only while PL DEV is open (no push-to-start on this account); pl-cron's phone push covers the closed app.
    nonisolated static func syncLive(_ items: [Waiting]) async {
        let running = Activity<WaitingAttributes>.activities.first
        guard let first = items.first else {
            for a in Activity<WaitingAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let state = WaitingAttributes.ContentState(count: items.count, first: String(first.words.prefix(120)), id: first.id, kind: first.kind)
        if let running { await running.update(ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(1800))); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? Activity.request(attributes: WaitingAttributes(), content: ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(1800)))
    }
}

struct ControlBoard: View {
    let model: AppModel
    @State private var runs: [Control.Run] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        List {
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) } }
            ClaudeAsks(model: model)
            ForEach(lanes, id: \.0) { lane in
                Section(lane.0) {
                    ForEach(lane.1) { r in
                        NavigationLink { ControlRunView(model: model, id: r.id) } label: {   // not a value link: see MindRow (12-03)
                            let (w, s) = Control.words(r.state, where: r.where_)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.label)
                                Label(w + (r.proof.map { ". " + $0 } ?? ""), systemImage: s).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                Text(Control.age(r)).font(.caption2).foregroundStyle(.tertiary)
                            }.frame(minHeight: 44, alignment: .leading)
                        }
                    }
                }
            }
            Section {
                NavigationLink { ControlRoutinesView(model: model) } label: {
                    Label("Scheduled routines: every timed job, with its last run", systemImage: "calendar.badge.clock").frame(minHeight: 44)
                }
            }
            if loaded && runs.isEmpty && error == nil {
                Section { ContentUnavailableView("Nothing has run this week", systemImage: "tray", description: Text("Start one from Buttons.")) }
            }
            if !loaded { Section { ProgressView("Reading the board") } }
        }
        .refreshable { await load() }
        .task {   // while anything is moving, look again every 5 seconds
            await load()
            while !Task.isCancelled, runs.contains(where: { ["queued", "running", "cancelling"].contains($0.state) }) {
                try? await Task.sleep(for: .seconds(5)); await load()
            }
        }
    }

    private var lanes: [(String, [Control.Run])] {
        let order = [("Needs you", ["needs_you"]), ("Running", ["queued", "running", "cancelling"]), ("Done", ["done"]), ("Failed", ["failed"]), ("Cancelled", ["cancelled"])]
        return order.compactMap { name, states in
            let items = runs.filter { states.contains($0.state) }
            return items.isEmpty ? nil : (name, items)
        }
    }

    private func load() async {
        do { runs = try await Control.get("api/pldev/runs", Control.Runs.self, model: model).runs; error = nil }
        catch { self.error = "The board could not be read: the console did not answer. Pull to try again." }
        loaded = true
    }
}

/// One card: where it ran, the proof, and what it made.
struct ControlRunView: View {
    let model: AppModel
    let id: String
    @State private var run: Control.Run?
    @State private var error: String?
    @State private var stopping = false
    @State private var button: Control.Button?
    @State private var again = false
    @State private var startedNew = false
    @State private var approved = 0   // bumps on a good Approve: the success haptic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let r = run {
                    let (w, s) = Control.words(r.state, where: r.where_)
                    Label(w, systemImage: s).font(.headline)
                    Text((r.where_ == "pc" ? "Ran on the PC" : "Ran on the server") + ". " + Control.age(r)).font(.footnote).foregroundStyle(.secondary)
                    if ["queued", "running", "needs_you"].contains(r.state) {
                        SwiftUI.Button(role: .destructive) {
                            stopping = true
                            Task { if let e = await Control.cancel(r.id, model: model) { error = e }; await load(); stopping = false }
                        } label: { Label("Cancel this job", systemImage: "stop.circle").frame(minHeight: 44) }
                        .buttonStyle(.bordered).disabled(stopping)
                    }
                    if r.state == "needs_you" {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                if let p = r.proof, !p.isEmpty { Text(p).font(.subheadline) }
                                if let b = button { Text(Control.scope(b, question: r.input)).font(.footnote).foregroundStyle(.secondary) }
                                SwiftUI.Button {
                                    stopping = true
                                    Task { if let e = await Control.approve(r.id, model: model) { error = e } else { approved += 1 }; await load(); stopping = false }
                                } label: { Label("Approve this one action", systemImage: "checkmark.seal").frame(maxWidth: .infinity, minHeight: 44) }
                                .buttonStyle(.borderedProminent).disabled(stopping)
                            }
                        } label: { Label("Waits for you", systemImage: "hand.raised") }
                    }
                    if ["done", "failed", "cancelled"].contains(r.state), let b = button, b.input == nil {
                        SwiftUI.Button { if b.cost != nil { again = true } else { runAgain(b) } } label: {
                            Label(startedNew ? "Started: see the Board" : "Run again" + (b.cost.map { ", costs " + $0 } ?? ""), systemImage: "arrow.clockwise").frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered).disabled(startedNew)
                        .confirmationDialog("\(b.label) costs \(b.cost ?? "")", isPresented: $again, titleVisibility: .visible) {
                            SwiftUI.Button("Start") { runAgain(b) }
                            SwiftUI.Button("Cancel", role: .cancel) {}
                        } message: { Text(Control.scope(b)) }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary) }
                    if let p = r.proof, !p.isEmpty { Text(p).font(.subheadline) }
                    if let o = r.output, !o.isEmpty {
                        Divider()
                        Text(o.hasPrefix("{") || o.hasPrefix("[") ? AttributedString(o) : ((try? AttributedString(markdown: o, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(o)))
                            .font(o.hasPrefix("{") || o.hasPrefix("[") ? .footnote.monospaced() : .body)
                            .textSelection(.enabled)
                    } else if r.state == "done" {
                        Text("This job made no text to show.").foregroundStyle(.secondary)
                    }
                } else if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                } else { ProgressView() }
            }.padding()
        }
        .navigationTitle(run?.label ?? "Run").navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .sensoryFeedback(.success, trigger: approved)
        .task { await load() }
    }

    private func load() async {
        do {
            run = try await Control.get("api/pldev/runs", Control.One.self, query: ["id": id], model: model).run
            if button == nil, let r = run {
                button = (try? await Control.get("api/pldev/runs/buttons", Control.Buttons.self, model: model))?.buttons.first { $0.id == r.button }
            }
        }
        catch { self.error = "This card could not be read. Pull to try again." }
    }

    private func runAgain(_ b: Control.Button) {
        Task { if let e = await Control.start(id: b.id, input: nil, model: model) { error = e } else { startedNew = true } }
    }
}

/// Every timed job in the house, from its real run record: the server's jobs from their own log (last 7 days),
/// the PC's scheduled tasks and board flows as the PC last posted them (every 30 minutes).
struct ControlRoutinesView: View {
    let model: AppModel
    @State private var r: Control.Routines?
    @State private var error: String?

    var body: some View {
        List {
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) } }
            if let r {
                if let h = r.heartbeat {
                    HUDSection("Heartbeat: when each loop last proved it was alive") {
                        beat("The PC's job loop", h.pc_loop, stale: 120)
                        beat("The PC's routine list", h.pc_list, stale: 3600)
                        beat("Second Mind sync", h.mind_sync, stale: 3600)
                        beat("Server jobs", h.server, stale: 1800)
                        Text("Ran today: \(ranToday(r)) of \(r.server.count + (r.pc?.tasks.count ?? 0)) routines").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                let day = Self.today(r)
                if !day.ran.isEmpty || !day.next.isEmpty {
                    // the day around now (video 7's NOW marker): what ran before it, what comes after it
                    HUDSection("Today") {
                        ForEach(day.ran, id: \.name) { e in Label { Text(e.name) + Text("  " + e.at.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary) } icon: { Image(systemName: "checkmark") }.font(.footnote) }
                        Label { Text("Now  ") + Text(Date.now, style: .time) } icon: { Image(systemName: "arrowtriangle.right.fill") }
                            .font(.footnote.weight(.semibold)).foregroundStyle(PLOS.gold).accessibilityLabel("Now")
                        ForEach(day.next, id: \.name) { e in Label { Text(e.name) + Text("  " + e.at.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary) } icon: { Image(systemName: "clock") }.font(.footnote) }
                        if day.frequent > 0 { Text("Plus \(day.frequent) that run every few minutes, not listed.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                let failing = (r.pc?.tasks ?? []).filter { $0.result.hasPrefix("failed") }
                if !failing.isEmpty {
                    HUDSection("Needs a look") {
                        ForEach(failing, id: \.self) { t in link(t.name, "Last run \(t.last): \(t.result)", "exclamationmark.triangle", source: t.runs, next: "Its command is above: run it on the PC to see the error, or tell a session the task's name.", purpose: t.purpose) }
                    }
                }
                HUDSection("On the PC" + (r.pc.map { ", as of " + Self.time($0.at) } ?? "")) {
                    if let pc = r.pc {
                        ForEach(pc.tasks, id: \.self) { t in link(t.name, (t.next == "N/A" ? "MANUAL · runs at sign-in or by hand. " : "") + "Last \(t.last): \(t.result)" + (t.next == "N/A" ? "" : ". Next \(t.next)"), t.result.hasPrefix("failed") ? "exclamationmark.triangle" : "checkmark.circle", source: t.runs, next: nil, purpose: t.purpose) }
                        ForEach(pc.flows, id: \.self) { f in link(f.name, "Board flow. Last \(f.last). Next in \(f.next)", "gearshape", source: f.saved.map { "Last made: " + $0 } ?? "A board flow in jarvis-os (it has not saved a file yet)", next: nil, purpose: f.purpose, wont: f.wont) }
                    } else {
                        Text("The PC has not posted its list yet. It does every 30 minutes while the board runs.").foregroundStyle(.secondary)
                    }
                }
                HUDSection("On the server, last 7 days") {
                    ForEach(r.server, id: \.self) { j in link(j.job, (j.button != nil ? "Has a button · " : "") + "\(j.runs) runs. Last \(Self.time(j.last))" + (j.result.map { ": " + $0 } ?? ""), "server.rack", source: j.source, next: nil, button: j.button, purpose: j.purpose, wont: j.wont) }
                }
            } else if error == nil { Section { ProgressView("Reading the routines") } }
        }
        .navigationTitle("Routines").navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func link(_ name: String, _ detail: String, _ symbol: String, source: String?, next: String?, button: String? = nil, purpose: String? = nil, wont: String? = nil) -> some View {
        NavigationLink { ControlRoutineDetail(model: model, name: name, detail: detail, source: source, next: next, button: button, purpose: purpose, wont: wont) } label: { row(name, detail, symbol) }
    }

    /// One loop's last proof of life; past its expected gap it says "late" in words (never colour alone).
    private func beat(_ name: String, _ iso: String?, stale: Double) -> some View {
        let d = iso.flatMap { (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0)) ?? (try? Date.ISO8601FormatStyle().parse($0)) ?? Self.local($0) }
        let late = d.map { Date().timeIntervalSince($0) > stale } ?? true
        return Label {   // Text's relative style keeps the age ticking on its own
            if let d { Text(name + ": ") + Text(d, style: .relative) + Text(" ago" + (late ? ", late" : "")) } else { Text(name + ": never seen") }
        } icon: { Image(systemName: late ? "exclamationmark.triangle" : "heart.fill") }.font(.footnote)
    }

    struct Mark { let name: String; let at: Date }

    /// Today's PC tasks and board flows around now: up to 6 that ran (latest first under the line's top), up to 6 still to come.
    /// Tasks that come round within the hour are counted, not listed. Server jobs carry no next time, so they are not here.
    static func today(_ r: Control.Routines) -> (ran: [Mark], next: [Mark], frequent: Int) {
        let cal = Calendar.current, now = Date.now
        let f = DateFormatter(); f.dateFormat = "M/d/yyyy h:mm:ss a"; f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/Los_Angeles")
        var ran: [Mark] = [], next: [Mark] = [], frequent = 0
        for t in r.pc?.tasks ?? [] {
            let l = f.date(from: t.last), n = f.date(from: t.next)
            if let l, let n, n.timeIntervalSince(l) < 3300 { frequent += 1; continue }
            if let l, cal.isDateInToday(l) { ran.append(Mark(name: t.name, at: l)) }
            if let n, cal.isDateInToday(n), n > now { next.append(Mark(name: t.name, at: n)) }
        }
        let posted = r.pc.flatMap { local($0.at) } ?? now
        for fl in r.pc?.flows ?? [] {   // "7h 15m" from when the PC posted its list
            let parts = fl.next.split(separator: " ")
            var secs = 0.0
            for p in parts { if let v = Double(p.dropLast()) { secs += v * (p.hasSuffix("d") ? 86400 : p.hasSuffix("h") ? 3600 : p.hasSuffix("m") ? 60 : 0) } }
            let at = posted.addingTimeInterval(secs)
            if secs > 0, cal.isDateInToday(at), at > now { next.append(Mark(name: fl.name, at: at)) }
        }
        return (Array(ran.sorted { $0.at < $1.at }.suffix(6)), Array(next.sorted { $0.at < $1.at }.prefix(6)), frequent)
    }

    /// The PC writes local time with no zone ("2026-12-03T07:38:22").
    static func local(_ s: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; f.timeZone = TimeZone(identifier: "America/Los_Angeles"); return f.date(from: s)
    }

    private func ranToday(_ r: Control.Routines) -> Int {
        let cal = Calendar.current
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let server = r.server.filter { (try? iso.parse($0.last)).map { cal.isDateInToday($0) } ?? false }.count
        let pcf = DateFormatter(); pcf.dateFormat = "M/d/yyyy h:mm:ss a"; pcf.locale = Locale(identifier: "en_US_POSIX")
        let pc = (r.pc?.tasks ?? []).filter { pcf.date(from: $0.last).map { cal.isDateInToday($0) } ?? false }.count
        return server + pc
    }

    private func row(_ name: String, _ detail: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
            Label(detail, systemImage: symbol).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
        }.frame(minHeight: 44, alignment: .leading)
    }

    static func time(_ iso: String) -> String {
        let f = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let d = (try? f.parse(iso)) ?? (try? Date.ISO8601FormatStyle().parse(iso)) { return d.formatted(date: .abbreviated, time: .shortened) }
        return iso   // the PC's local time has no zone: shown as written
    }

    private func load() async {
        do { r = try await Control.get("api/pldev/runs/routines", Control.Routines.self, model: model); error = nil }
        catch { self.error = "The routines could not be read: the console did not answer. Pull to try again." }
    }
}

/// One routine, opened: its last result in full, where it comes from, and what to do next (his rule 12-03).
struct ControlRoutineDetail: View {
    let model: AppModel
    let name: String, detail: String
    let source: String?, next: String?, button: String?
    var purpose: String? = nil, wont: String? = nil
    @State private var note: String?
    @State private var busy = false
    @State private var cost: String?
    @State private var ask = false

    var body: some View {
        List {
            HUDSection("What it is for") {
                Text(purpose ?? "Not written yet. Its source below says where to look.").foregroundStyle(purpose == nil ? .secondary : .primary)
                if let wont { Label("Will not: " + wont, systemImage: "hand.raised").font(.footnote) }
            }
            HUDSection("Last run") { Text(detail).textSelection(.enabled) }
            HUDSection("Where it comes from") {
                Text(source ?? "Not recorded: the PC has not posted this yet. It does every 30 minutes.").font(.footnote.monospaced()).textSelection(.enabled)
            }
            HUDSection("Next step") {
                if let button {
                    SwiftUI.Button { if cost != nil { ask = true } else { start(button) } } label: {
                        Label("Run it now" + (cost.map { ", costs " + $0 } ?? ""), systemImage: "play.circle").frame(minHeight: 44)
                    }
                    .disabled(busy || note != nil)
                    .confirmationDialog("\(name) costs \(cost ?? "")", isPresented: $ask, titleVisibility: .visible) {
                        SwiftUI.Button("Start") { start(button) }
                        SwiftUI.Button("Cancel", role: .cancel) {}
                    }
                } else {
                    Text(next ?? "Nothing to do: it runs on its own schedule. To run it now, ask a session by its name.").foregroundStyle(.secondary)
                }
                if let note { Text(note).font(.footnote) }
            }
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .task {   // the price comes from the button itself, so a paid run always asks first
            if let button { cost = (try? await Control.get("api/pldev/runs/buttons", Control.Buttons.self, model: model))?.buttons.first { $0.id == button }?.cost }
        }
    }

    private func start(_ id: String) {
        busy = true
        Task { note = await Control.start(id: id, input: nil, model: model) ?? "Started: it is on the Board."; busy = false }
    }
}
