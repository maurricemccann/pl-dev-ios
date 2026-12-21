import SwiftUI
import UserNotifications

/// The Second Mind (his pick 12-03, S361: "The vault, living"): the house's mind, read on the phone. Rulings, plans, the Codex,
/// sessions, searchable and current. Read only. It asks the PC's board first (the "board" address, live) and falls back to the
/// cloud copy on pl-cron (the "console" address with the PL DEV key) when the PC is asleep, and always says which it read.
/// Jarvis stays the PC; this is the mind above it. Spec: vault Plans/SPEC — THE SECOND MIND ON THE PHONE (S361).md
@MainActor enum MindSection: PLSection {
    static let manifest = SectionManifest(id: "mind", title: "The Second Mind", symbol: "brain", needsKeys: [], needsOrigins: ["console"])
    static func makeRoot(model: AppModel) -> AnyView { AnyView(MindHome(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }
}

/// The mind's calls: the PC first (4 seconds), then the cloud copy. Same answers from both.
@MainActor enum Mind {
    struct Meta: Decodable, Identifiable, Hashable {
        let path: String; let title: String; let room: String?
        let status: String?; let updated: String?; let line: String?; let snippet: String?
        var id: String { path }
    }
    struct Room: Decodable, Identifiable { let room: String; let count: Int; let notes: [Meta]; var id: String { room } }
    struct Rooms: Decodable { let rooms: [Room] }
    struct Search: Decodable { let count: Int?; let hits: [Meta] }
    struct Commit: Decodable, Identifiable { let commit: String; let at: String; let line: String; let notes: [Meta]?; var id: String { commit } }
    struct Today: Decodable { let commits: [Commit]; let copied: String? }
    struct Note: Decodable { let path: String; let title: String; let room: String?; let status: String?; let updated: String?; let body: String }

    enum Source: Equatable { case pc, cloud(String?) }

    static func get<T: Decodable>(_ k: String, _ type: T.Type, query: [String: String] = [:], model: AppModel) async throws -> (T, Source) {
        guard let http = model.http else { throw PlainError(message: "The console is not in your config yet.") }
        if let d = try? await http.send(RequestPlan(origin: "board", path: "api/mind/\(k)", query: query), timeout: 4, cache: false),
           let v = try? JSONDecoder().decode(T.self, from: d) {
            return (v, .pc)
        }
        do {
            let d = try await http.send(RequestPlan(origin: "console", path: "api/pldev/mind/\(k)", query: query), timeout: 25, cache: false)
            let copied = (try? JSONDecoder().decode(Today.self, from: d))?.copied
            return (try JSONDecoder().decode(T.self, from: d), .cloud(copied))
        } catch {
            throw PlainError(message: "The mind could not be reached: the PC is asleep and the cloud copy did not answer. Pull to try again.")
        }
    }
}

enum MindTab: String, CaseIterable, Identifiable {
    case today = "Today", rooms = "Rooms", search = "Search", buttons = "Buttons", board = "Board"
    var id: String { rawValue }
}

struct MindHome: View {
    let model: AppModel
    @State private var tab: MindTab = .today
    @State private var waiting = 0

    var body: some View {
        Group {
            switch tab {
            case .today: MindToday(model: model)
            case .rooms: MindRooms(model: model)
            case .search: MindSearch(model: model)
            case .buttons: ControlButtons(model: model, tab: $tab)
            case .board: ControlBoard(model: model)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Show", selection: $tab) { ForEach(MindTab.allCases) { Text($0 == .board && waiting > 0 ? "Board · \(waiting)" : $0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6).background(.bar)
        }
        .sensoryFeedback(PLHaptic.select, trigger: tab)
        .onAppear {   // one-shot: a link or control asked for a tab
            if let t = UserDefaults.standard.string(forKey: "pldev.mind.open"), let want = MindTab.allCases.first(where: { $0.rawValue.lowercased() == t }) { tab = want }
            UserDefaults.standard.removeObject(forKey: "pldev.mind.open")
        }
        .task {   // what waits for him, on the Board label and the app icon (Apple's badge); every 30 s while the Mind is open
            while !Task.isCancelled {
                if let items = await Control.waiting(model: model) {   // a failed read keeps the last count and badge
                    waiting = items.count
                    try? await UNUserNotificationCenter.current().setBadgeCount(waiting)
                    await Control.syncLive(items)
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .navigationTitle("The Second Mind")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Which mind answered: the live PC, or the copy and how old it is.
struct MindSourceLine: View {
    let source: Mind.Source
    var body: some View {
        switch source {
        case .pc: Label("Live from the PC", systemImage: "desktopcomputer").font(.footnote).foregroundStyle(.secondary)
        case .cloud(let at):
            Label(at.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }.map { "Cloud copy, " + $0.formatted(.relative(presentation: .named)) } ?? "Cloud copy (the PC is asleep)",
                  systemImage: "icloud").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct MindRow: View {
    let m: Mind.Meta
    var body: some View {
        // a destination, not a value: the home stack's path is [String], so a value link highlighted and opened nothing (12-03)
        NavigationLink { MindNoteView(model: AppModel.shared, path: m.path) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(m.title).font(.body.weight(.medium)).lineLimit(2)
                if let s = m.snippet ?? m.line, !s.isEmpty { Text(s).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                Text([m.room, m.status].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44, alignment: .leading)
        }
    }
}

// MARK: Today: what the mind learned since midnight, commit by commit

struct MindToday: View {
    let model: AppModel
    var top: AnyView? = nil   // Psyclaupse's Today puts its panels here so they scroll with the list (12-20)
    /// The last look before this launch, read once, so a pull to refresh does not empty the list.
    static let since: String? = {
        let key = "pldev.mind.lastLook", prev = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.set(ISO8601DateFormatter().string(from: Date()), forKey: key)
        return prev
    }()
    /// Commits newest first, each keeping only the notes no newer commit already lists; commits left empty are dropped.
    static func firstSeen(_ commits: [Mind.Commit]) -> [(Mind.Commit, [Mind.Meta])] {
        var seen = Set<String>()
        return commits.compactMap { c in
            let fresh = (c.notes ?? []).filter { seen.insert($0.path).inserted }
            return fresh.isEmpty ? nil : (c, fresh)
        }
    }

    var body: some View {
        Loaded(load: {
            // what changed since he last looked (his pick 12-03): he sleeps by day, so "midnight" cut his night in half
            try await Mind.get("today", Mind.Today.self, query: MindToday.since.map { ["since": $0] } ?? [:], model: model)
        }) { pair, _ in
            let (t, src) = pair
            List {
                if let top { Section { top.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)) } }
                Section { MindSourceLine(source: src) }
                MindBringBack(model: model)
                if t.commits.isEmpty {
                    ContentUnavailableView(MindToday.since == nil ? "Nothing new yet today" : "Nothing new since you last looked", systemImage: "moon.stars", description: Text("The mind changes when a session commits to the vault."))
                }
                // each note once, under its newest change (his 12-03: NEXT SESSION showed once per commit that touched it)
                ForEach(MindToday.firstSeen(t.commits), id: \.0.id) { c, notes in
                    Section {
                        ForEach(notes) { MindRow(m: $0) }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.line).textCase(nil).font(.subheadline).foregroundStyle(.primary)
                            Text(ISO8601DateFormatter().date(from: c.at)?.formatted(date: .omitted, time: .shortened) ?? c.at).textCase(nil).font(.caption2)
                        }
                    }
                }
            }
        }
    }
}

/// One older note of his, back in front of him today (his pick 12-03; Risko & Gilbert 2016: what is stored outside
/// is remembered less, so the mind brings it back). PC only: when the PC is off the card stays away, never a guess.
struct MindBringBack: View {
    let model: AppModel
    struct Back: Decodable { let day: String; let note: Note? }
    struct Note: Decodable { let path: String; let title: String; let room: String; let excerpt: String }
    @State private var back: Note?

    var body: some View {
        Group {
            if let n = back {
                Section("From your mind, a while back") {
                    NavigationLink { MindNoteView(model: model, path: n.path) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n.title).font(.headline)
                            Text(n.excerpt).font(.subheadline).foregroundStyle(.secondary).lineLimit(5)
                            Text(n.room + " · not opened in 30 days").font(.caption2).foregroundStyle(.tertiary)
                        }.padding(.vertical, 2)
                    }
                }
            }
        }
        .task {
            guard let http = model.http, let d = try? await http.send(RequestPlan(origin: "board", path: "api/mind/bringback"), timeout: 4, cache: false) else { return }
            back = (try? JSONDecoder().decode(Back.self, from: d))?.note
        }
    }
}

// MARK: Rooms: Rulings, Sessions, Plans, Codex... newest first

struct MindRooms: View {
    let model: AppModel
    var body: some View {
        Loaded(load: { try await Mind.get("rooms", Mind.Rooms.self, model: model) }) { pair, _ in
            let (r, src) = pair
            List {
                Section { MindSourceLine(source: src) }
                ForEach(r.rooms) { room in
                    NavigationLink {
                        List { ForEach(room.notes) { MindRow(m: $0) } }
                            .navigationTitle(room.room).navigationBarTitleDisplayMode(.inline).plGround()
                    } label: {
                        LabeledContent(room.room, value: room.count.formatted()).frame(minHeight: 44)
                    }
                }
            }
        }
    }
}

// MARK: Search: one box across the whole mind

struct MindSearch: View {
    let model: AppModel
    @State private var q = ""
    @State private var hits: [Mind.Meta] = []
    @State private var source: Mind.Source?
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        List {
            if let source { Section { MindSourceLine(source: source) } }
            if let failure { Text(failure).foregroundStyle(.secondary) }
            else if !busy && source != nil && hits.isEmpty {
                ContentUnavailableView.search(text: q)
            }
            ForEach(hits) { MindRow(m: $0) }
        }
        .overlay { if busy { PLLoader() } }
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search the mind")
        .onSubmit(of: .search) { Task { await run() } }
        .plGround()
    }

    private func run() async {
        let term = q.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else { return }
        busy = true; defer { busy = false }
        do {
            let (s, src) = try await Mind.get("search", Mind.Search.self, query: ["q": term], model: model)
            hits = s.hits; source = src; failure = nil
        } catch { failure = plainSentence(error) }
    }
}

// MARK: One note, readable, its [[links]] tappable

struct MindNoteView: View {
    let model: AppModel
    let path: String
    @State private var linked: Mind.Meta?

    var body: some View {
        Loaded(load: { try await Mind.get("note", Mind.Note.self, query: ["path": path], model: model) }) { pair, _ in
            let (n, src) = pair
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    MindSourceLine(source: src)
                    Text([n.room, n.status, n.updated].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(MindText.blocks(n.body).enumerated()), id: \.offset) { _, b in b }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .navigationTitle(n.title).navigationBarTitleDisplayMode(.inline)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "plmind" else { return .systemAction }
                let name = (url.host(percentEncoded: false) ?? "") + url.path(percentEncoded: false)
                Task { await follow(name) }
                return .handled
            })
        }
        .navigationDestination(item: $linked) { MindNoteView(model: model, path: $0.path) }
    }

    /// A [[wikilink]] names a note by its file name: open the hit whose file name matches, else the best hit.
    private func follow(_ name: String) async {
        guard let (s, _) = try? await Mind.get("search", Mind.Search.self, query: ["q": name], model: model) else { return }
        let want = name.lowercased()
        linked = s.hits.first { ($0.path as NSString).lastPathComponent.lowercased() == want + ".md" || $0.title.lowercased() == want } ?? s.hits.first
    }
}

/// Markdown to readable blocks: headings, lists, quotes, code, paragraphs. Inline marks and links through Apple's own parser.
enum MindText {
    static func blocks(_ body: String) -> [AnyView] {
        var text = body
        if text.hasPrefix("---\n"), let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        var out: [AnyView] = [], para: [String] = [], code: [String]? = nil
        func flush() {
            if !para.isEmpty { out.append(AnyView(Text(inline(para.joined(separator: " "))).font(.body))); para = [] }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { out.append(AnyView(Text(c.joined(separator: "\n")).font(.footnote.monospaced()).padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading).background(.quaternary, in: .rect(cornerRadius: 6)))); code = nil }
                else { flush(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("#") {
                flush()
                let level = line.prefix(while: { $0 == "#" }).count
                let t = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                out.append(AnyView(Text(inline(t)).font(level <= 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline).padding(.top, 6)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.first?.isNumber == true && line.contains(". ") {
                flush()
                out.append(AnyView(HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(line.hasPrefix("- ") || line.hasPrefix("* ") ? "•" : String(line.prefix(while: { $0 != "." })) + ".").foregroundStyle(.secondary)
                    Text(inline(line.hasPrefix("- ") || line.hasPrefix("* ") ? String(line.dropFirst(2)) : String(line.drop(while: { $0 != " " }).dropFirst())))
                }))
            } else if line.hasPrefix(">") {
                flush()
                out.append(AnyView(Text(inline(String(line.drop(while: { $0 == ">" || $0 == " " })))).italic().foregroundStyle(.secondary).padding(.leading, 10)))
            } else if line.hasPrefix("|") || line == "---" {
                flush()
                if line != "---" { out.append(AnyView(Text(line).font(.footnote.monospaced()).foregroundStyle(.secondary))) }
            } else {
                para.append(line)
            }
        }
        flush()
        if let c = code { out.append(AnyView(Text(c.joined(separator: "\n")).font(.footnote.monospaced()))) }
        return out
    }

    /// Inline markdown; [[Note]] and [[Note|shown]] become plmind:// links the note view follows.
    static func inline(_ s: String) -> AttributedString {
        var t = s
        while let open = t.range(of: "[["), let close = t.range(of: "]]", range: open.upperBound..<t.endIndex) {
            let inner = String(t[open.upperBound..<close.lowerBound])
            let parts = inner.split(separator: "|", maxSplits: 1).map(String.init)
            let target = (parts.first ?? inner).components(separatedBy: "#").first ?? inner
            let shown = parts.count > 1 ? parts[1] : target
            let enc = target.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? target
            t.replaceSubrange(open.lowerBound..<close.upperBound, with: "[\(shown)](plmind://\(enc))")
        }
        return (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
