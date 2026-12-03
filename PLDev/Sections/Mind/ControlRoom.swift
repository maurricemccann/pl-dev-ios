import SwiftUI

/// The Control Room (his picks 12-03, S361): buttons that start known jobs, and one board of everything running.
/// Every call goes to the console with the PL DEV key; the server runs its own jobs, the PC claims its cards.
/// Only the buttons the console lists can run. Spec: vault Plans/SPEC — THE CONTROL ROOM (S361).md
@MainActor enum Control {
    struct Button: Decodable, Identifiable, Hashable {
        let id: String; let label: String; let group: String; let place: String
        let makes: String; let reader: String; let input: String?; let asks: Bool?; let cost: String?
        enum CodingKeys: String, CodingKey { case id, label, group, place = "where", makes, reader, input, asks, cost }
    }
    struct Buttons: Decodable { let buttons: [Button] }
    struct Run: Decodable, Identifiable, Hashable {
        let id: String; let button: String; let label: String; let state: String; let where_: String
        let created: String; let finished: String?; let proof: String?; let output: String?
    }
    struct Runs: Decodable { let runs: [Run] }
    /// Every scheduled routine, from its real run record (the routine list, his pick 12-03).
    struct Routines: Decodable {
        struct Job: Decodable, Hashable { let job: String; let runs: Int; let last: String; let result: String? }
        struct Timed: Decodable, Hashable { let name: String; let next: String; let last: String; let result: String }
        struct Flow: Decodable, Hashable { let name: String; let last: String; let next: String }
        struct PC: Decodable { let at: String; let tasks: [Timed]; let flows: [Flow] }
        let server: [Job]; let pc: PC?
    }
    struct One: Decodable { let run: Run }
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

    static func start(_ b: Button, input: String?, model: AppModel) async -> String? {
        guard let http = model.http else { return "The console is not in your config yet." }
        do {
            var obj: [String: String] = ["button": b.id]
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
                                Text((b.place == "pc" ? "Runs on the PC" : "Runs on the server") + (b.cost.map { ". Costs \($0)" } ?? ". Free")).font(.caption2).foregroundStyle(.tertiary)
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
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
        }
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
                Section { Text("Makes \(button.makes)." + (button.cost.map { " Costs \($0), paid from the Console credit." } ?? "")).font(.footnote).foregroundStyle(.secondary) }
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

struct ControlBoard: View {
    let model: AppModel
    @State private var runs: [Control.Run] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        List {
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) } }
            ForEach(lanes, id: \.0) { lane in
                Section(lane.0) {
                    ForEach(lane.1) { r in
                        NavigationLink(value: r) {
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
                Section { Text("Nothing has run in the last seven days. Start one from Buttons.").foregroundStyle(.secondary) }
            }
            if !loaded { Section { ProgressView("Reading the board") } }
        }
        .navigationDestination(for: Control.Run.self) { ControlRunView(model: model, id: $0.id) }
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
        .task { await load() }
    }

    private func load() async {
        do { run = try await Control.get("api/pldev/runs", Control.One.self, query: ["id": id], model: model).run }
        catch { self.error = "This card could not be read. Pull to try again." }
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
                let failing = (r.pc?.tasks ?? []).filter { $0.result.hasPrefix("failed") }
                if !failing.isEmpty {
                    Section("Needs a look") {
                        ForEach(failing, id: \.self) { t in row(t.name, "Last run \(t.last): \(t.result)", "exclamationmark.triangle") }
                    }
                }
                Section("On the PC" + (r.pc.map { ", as of " + Self.time($0.at) } ?? "")) {
                    if let pc = r.pc {
                        ForEach(pc.tasks, id: \.self) { t in row(t.name, "Last \(t.last): \(t.result). Next \(t.next)", t.result.hasPrefix("failed") ? "exclamationmark.triangle" : "checkmark.circle") }
                        ForEach(pc.flows, id: \.self) { f in row(f.name, "Board flow. Last \(f.last). Next in \(f.next)", "gearshape") }
                    } else {
                        Text("The PC has not posted its list yet. It does every 30 minutes while the board runs.").foregroundStyle(.secondary)
                    }
                }
                Section("On the server, last 7 days") {
                    ForEach(r.server, id: \.self) { j in row(j.job, "\(j.runs) runs. Last \(Self.time(j.last))" + (j.result.map { ": " + $0 } ?? ""), "server.rack") }
                }
            } else if error == nil { Section { ProgressView("Reading the routines") } }
        }
        .navigationTitle("Routines").navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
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
