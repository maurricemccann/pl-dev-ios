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
    /// nil when the board did not answer: a failed read is not "nothing waits".
    static func queueRows(model: AppModel) async -> [String]? {
        guard let d = try? await raw(RequestPlan(origin: "board", path: "api/push-queue"), model: model),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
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
            else if !searched { Text("Search the whole vault. Every result shows the note it came from.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
            ForEach(hits) { h in
                NavigationLink { JarvisNote(model: model, path: h.path) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(h.title ?? (h.path as NSString).lastPathComponent).font(Font.pl(.headline)).lineLimit(2)
                        if let s = h.snippet, !s.isEmpty { Text(Self.marked(s)).font(Font.pl(.subheadline)).foregroundStyle(.secondary).lineLimit(4) }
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
                        Text(n.text ?? "").font(Font.pl(.body)).textSelection(.enabled)
                        if n.truncated == true { Text("Cut short: the first part of \(n.chars ?? 0) characters. The whole note is in the vault on the PC.").font(Font.pl(.caption)).foregroundStyle(.secondary) }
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
            SwiftUI.Button { Task { await give() } } label: { Text(busy ? "Giving" : "Give").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }
                .buttonStyle(.borderedProminent).disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let result { Text(result).font(Font.pl(.footnote)).foregroundStyle(ok ? .primary : PLTone.bad) }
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
                    HStack { Image(systemName: "gearshape.2"); Text(line).font(Font.pl(.footnote)); Spacer(); Image(systemName: "chevron.right").font(Font.pl(.caption2)) }
                        .frame(minHeight: PLMetric.touch).padding(.horizontal, 16).contentShape(Rectangle())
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
    @State private var unread = false
    var body: some View {
        Group {
            if unread { HUDSection("Waiting on you") { Text("The board did not answer, so held outputs and keep-or-cut asks may be missing.").font(Font.pl(.caption)).foregroundStyle(.secondary) } }
            else if !rows.isEmpty { HUDSection("Waiting on you") { ForEach(rows, id: \.self) { Text($0).font(Font.pl(.footnote)) } } }
        }
        .task {
            if let read = await Jarvis.queueRows(model: model) { rows = read; unread = false } else { unread = true }
        }
    }
}
