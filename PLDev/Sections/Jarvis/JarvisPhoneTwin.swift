import SwiftUI

// The phone twin (Jarvis rebuild phase 5, S368): the board's cheap ping for "PC up", brain search for Notes, GIVE with a receipt for Inbox, the job and queue lines,
// and Claude (through PL Call's session API) for Ask, with the Oracle as the fallback when the call window is closed. The board address and the call key come from
// his config, never from this public repo. Routes: api/ping, api/brain/search, api/brain/get, api/give, api/jobs, api/push-queue; rc/api/sessions/call/*.

extension Jarvis {
    enum PC: Equatable { case unknown, up, paused, down }
    struct Ping: Decodable { let ok: Bool?; let up: Bool?; let paused: Bool? }
    struct BrainHit: Decodable, Identifiable, Hashable { let path: String; let title: String?; let snippet: String?; let score: Double?; var id: String { path } }
    struct BrainSearch: Decodable { let ok: Bool?; let hits: [BrainHit]?; let error: String? }
    struct BrainNote: Decodable { let ok: Bool?; let path: String?; let text: String?; let truncated: Bool?; let chars: Int?; let error: String? }
    struct GiveReply: Decodable { let ok: Bool?; let receipt: String?; let chars: Int?; let error: String? }
    struct Job: Decodable { let id: String; let last_run: String?; let state: String? }
    struct Jobs: Decodable { let jobs: [Job]? }

    /// "PC up" is one cheap ping on its own, never inferred from a heavy stats read. One miss is not "down": it is retried once a moment later, and only two
    /// misses in a row say so. A paused PC (Game Mode) is its own state.
    @MainActor final class PCWatch {
        private(set) var state: PC = .unknown
        func check(model: AppModel) async -> PC {
            for attempt in 0..<2 {
                if let p = await ping(model: model), p.ok == true { state = p.paused == true ? .paused : .up; return state }
                if attempt == 0 { try? await Task.sleep(for: .seconds(2)) }
            }
            state = .down
            return state
        }
        private func ping(model: AppModel) async -> Ping? {
            guard let http = model.http, let d = try? await http.send(RequestPlan(origin: "board", path: "api/ping"), timeout: 5, cache: false) else { return nil }
            return try? JSONDecoder().decode(Ping.self, from: d)
        }
    }

    static func get<T: Decodable>(_ path: String, query: [String: String], _ type: T.Type, model: AppModel) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await raw(RequestPlan(origin: "board", path: path, query: query), model: model))
    }

    /// What waits on his tap beyond the approvals already counted: held outputs and jobs the board asks him to keep or cut. Rows say what they are.
    static func queueRows(model: AppModel) async -> [String] {
        guard let d = try? await raw(RequestPlan(origin: "board", path: "api/push-queue"), model: model),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [] }
        func rows(_ key: String, _ what: String) -> [String] {
            ((j[key] as? [Any]) ?? []).map { item in
                let m = item as? [String: Any] ?? [:]
                let name = (m["id"] ?? m["job"] ?? m["title"] ?? "") as? String ?? "\(item)"
                let why = (m["why"] ?? m["reason"] ?? m["question"]) as? String
                return what + ": " + name + (why.map { " (" + $0 + ")" } ?? "")
            }
        }
        return rows("held", "Held") + rows("jobs_to_decide", "Keep or cut")
    }
}

// MARK: Notes: the brain's search, every hit citing its path

struct JarvisNotes: View {
    let model: AppModel
    @State private var q = ""
    @State private var hits: [Jarvis.BrainHit] = []
    @State private var busy = false
    @State private var failure: String?
    @State private var searched = false

    var body: some View {
        List {
            if let failure { Text(failure).foregroundStyle(.secondary) }
            else if searched && !busy && hits.isEmpty { ContentUnavailableView.search(text: q) }
            else if !searched { Text("Search the whole vault. Every result shows the note it came from.").font(.footnote).foregroundStyle(.secondary) }
            ForEach(hits) { h in
                NavigationLink { JarvisNote(model: model, path: h.path) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(h.title ?? (h.path as NSString).lastPathComponent).font(.headline).lineLimit(2)
                        if let s = h.snippet, !s.isEmpty { Text(Self.marked(s)).font(.subheadline).foregroundStyle(.secondary).lineLimit(4) }
                        Text(h.path).font(.caption2.monospaced()).foregroundStyle(.tertiary).lineLimit(2)
                    }
                }
            }
        }
        .overlay { if busy { PLLoader() } }
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search the notes")
        .onSubmit(of: .search) { Task { await run() } }
        .plGround()
    }

    /// The snippet marks the matched word in [brackets]: bold it, drop the brackets.
    static func marked(_ s: String) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(s)
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            out += AttributedString(String(rest[..<open]))
            var word = AttributedString(String(rest[rest.index(after: open)..<close])); word.font = .subheadline.bold(); word.foregroundColor = .primary
            out += word
            rest = rest[rest.index(after: close)...]
        }
        return out + AttributedString(String(rest))
    }

    private func run() async {
        let term = q.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else { return }
        busy = true; defer { busy = false }
        do {
            let r = try await Jarvis.get("api/brain/search", query: ["q": term, "k": "12"], Jarvis.BrainSearch.self, model: model)
            if r.ok == false { failure = r.error ?? "The search did not answer."; hits = [] } else { hits = r.hits ?? []; failure = nil }
            searched = true
        } catch { failure = plainSentence(error); searched = true }
    }
}

struct JarvisNote: View {
    let model: AppModel
    let path: String
    var body: some View {
        Loaded(load: { try await Jarvis.get("api/brain/get", query: ["path": path], Jarvis.BrainNote.self, model: model) }) { n, _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(path).font(.caption.monospaced()).foregroundStyle(.secondary)
                    if n.ok == false { Text(n.error ?? "That note could not be read.") }
                    else {
                        Text(n.text ?? "").font(.body).textSelection(.enabled)
                        if n.truncated == true { Text("Cut short: the first part of \(n.chars ?? 0) characters. The whole note is in the vault on the PC.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .padding().frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle((path as NSString).lastPathComponent).navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: Give: text in, a receipt out

struct JarvisGive: View {
    let model: AppModel
    @State private var text = ""
    @State private var busy = false
    @State private var result: String?
    @State private var ok = false

    var body: some View {
        Section("Give") {
            TextField("A thought, a link, anything to keep", text: $text, axis: .vertical).lineLimit(1...6)
            SwiftUI.Button { Task { await give() } } label: { Text(busy ? "Giving" : "Give").frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(.borderedProminent).disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let result { Text(result).font(.footnote).foregroundStyle(ok ? .primary : PLTone.bad) }
        }
        .sensoryFeedback(.success, trigger: ok ? result : nil)
    }

    private func give() async {
        busy = true; defer { busy = false }
        do {
            let r = try await Jarvis.post("api/give", ["text": text], Jarvis.GiveReply.self, model: model)
            if r.ok == true { ok = true; result = "Received" + (r.chars.map { ", \($0) characters" } ?? "") + ". " + (r.receipt ?? ""); text = "" }
            else { ok = false; result = r.error ?? "The board did not take it. Your text is still here." }
        } catch { ok = false; result = plainSentence(error) + " Your text is still here." }
    }
}

// MARK: Today's one line of jobs

struct JarvisJobsLine: View {
    let model: AppModel
    let open: () -> Void
    @State private var line: String?

    var body: some View {
        Group {
            if let line {
                SwiftUI.Button(action: open) {
                    HStack { Image(systemName: "gearshape.2"); Text(line).font(.footnote); Spacer(); Image(systemName: "chevron.right").font(.caption2) }
                        .frame(minHeight: 44).padding(.horizontal, 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityHint("Opens the Board")
            }
        }
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(120)) } }
    }

    private func load() async {
        guard let jobs = (try? await Jarvis.get("api/jobs", Jarvis.Jobs.self, model: model))?.jobs, !jobs.isEmpty else { line = nil; return }
        // the board writes last_run in the PC's local time with no zone; the phone and the PC share a time zone at home, so "today" is the phone's local date
        let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
        let today = day.string(from: Date())
        let ran = jobs.filter { ($0.last_run ?? "").hasPrefix(today) }.count, held = jobs.filter { $0.state == "held" }.count
        line = "\(ran) \(ran == 1 ? "job" : "jobs") ran today" + (held > 0 ? ", \(held) held" : "")
    }
}

/// Held outputs and keep-or-cut asks under the Approvals room, so the count on its tab has something to open.
struct JarvisQueueRows: View {
    let model: AppModel
    @State private var rows: [String] = []
    var body: some View {
        Group {
            if !rows.isEmpty { HUDSection("Waiting on you") { ForEach(rows, id: \.self) { Text($0).font(.footnote) } } }
        }
        .task { rows = await Jarvis.queueRows(model: model) }
    }
}

// MARK: Ask: Claude through PL Call's session, the Oracle when the window is closed

struct JarvisAskRoom: View {
    let model: AppModel
    private struct Line: Identifiable { let id: Int; let mine: Bool; let text: String }
    @State private var title: String?
    @State private var lines: [Line] = []
    @State private var text = ""
    @State private var note: String?
    @State private var oracle = false

    private var key: String? { model.config?.key("call").flatMap { $0.isEmpty ? nil : $0 } }
    private var closed: Bool { title?.contains("window closed") == true }

    var body: some View {
        if oracle {
            VStack(spacing: 0) {
                SwiftUI.Button("Back to Claude") { oracle = false }.frame(minHeight: 44)
                JarvisView(model: model)   // the Oracle and the other brains, as before
            }
        } else {
            VStack(spacing: 0) {
                if closed {
                    VStack(spacing: 8) {
                        Text("The Claude window on the PC is closed, so Claude cannot hear you.").font(.subheadline)
                        SwiftUI.Button("Ask the Oracle instead") { oracle = true }.buttonStyle(.borderedProminent).frame(minHeight: 44)
                    }.padding()
                } else if title == nil, note == nil { ProgressView().padding() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { l in
                            Text(l.text).font(.subheadline).padding(10).frame(maxWidth: .infinity, alignment: l.mine ? .trailing : .leading)
                                .background(l.mine ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }
                        if lines.isEmpty, !closed { Text("Ask Claude here. It reaches your main Claude window as a message.").font(.footnote).foregroundStyle(.secondary) }
                    }.padding()
                }
                if let note { Text(note).font(.caption).foregroundStyle(.secondary).padding(.horizontal) }
                HStack {
                    TextField("Ask Claude", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
                    SwiftUI.Button { Task { await send() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title2).frame(minWidth: 44, minHeight: 44) }
                        .disabled(closed || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Send")
                }.padding([.horizontal, .bottom])
            }
            .plGround()
            .task { while !Task.isCancelled { await refresh(); try? await Task.sleep(for: .seconds(3)) } }
        }
    }

    private func refresh() async {
        guard let http = model.http, let key, model.config?.origins["call"] != nil else { note = "Claude needs the call address and key in your config."; title = ""; return }
        guard let s = try? await http.send(RequestPlan(origin: "call", path: "rc/api/sessions"), extraHeaders: ["X-Call-Key": key], timeout: 8, cache: false),
              let sessions = (try? JSONSerialization.jsonObject(with: s)) as? [[String: Any]] else { note = "The PC did not answer: is it awake and on Tailscale?"; title = ""; return }
        title = sessions.first?["title"] as? String ?? ""
        if !closed { note = nil }
        guard let d = try? await http.send(RequestPlan(origin: "call", path: "rc/api/sessions/call/events", query: ["limit": "60"]), extraHeaders: ["X-Call-Key": key], timeout: 8, cache: false),
              let events = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["events"] as? [[String: Any]] else { return }
        lines = events.enumerated().compactMap { i, e in
            guard let t = e["text"] as? String, !t.isEmpty, e["type"] == nil || e["type"] as? String == "message" else { return nil }
            let role = e["role"] as? String ?? ""
            guard role == "assistant" || role == "user" || role == "phone" else { return nil }
            return Line(id: i, mine: role != "assistant", text: t)
        }
    }

    private func send() async {
        guard let http = model.http, let key else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["text": text.trimmingCharacters(in: .whitespacesAndNewlines)])
        do {
            _ = try await http.send(RequestPlan(origin: "call", method: "POST", path: "rc/api/sessions/call/send", headers: ["content-type": "application/json"], body: body),
                                    idempotent: false, extraHeaders: ["X-Call-Key": key], timeout: 15)
            text = ""; note = nil; await refresh()
        } catch { note = "The message did not reach the PC. Your text is still here." }
    }
}
