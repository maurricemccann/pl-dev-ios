import SwiftUI

/// The pl-os rooms whose content lives inside pl-os itself (atlas, the Source interview, the Codex tool, comment drafts,
/// the catalog matrix, Notion), read from pl-os's PL DEV door (origin "os"), plus the Craft room.
@MainActor enum OS {
    static func get<T: Decodable>(_ name: String, _ type: T.Type, model: AppModel) async throws -> T {
        guard let http = model.http else { throw Console.Problem.notSetUp }
        return try JSONDecoder().decode(DataWrap<T>.self, from: try await http.send(RequestPlan(origin: "os", path: "api/pldev/\(name)"), timeout: 30)).data
    }
}

// MARK: - Atlas (/atlas)

struct AtlasView: View {
    let model: AppModel
    struct Node: Decodable, Identifiable, Hashable { let id: String; let label: String; let zone: String; let blurb: String?; let what: String?; let does: [String]?; let use: String?; let control: String?; let link: String?
        let x: Double?; let y: Double?; let w: Double?; let h: Double? }
    struct Edge: Decodable, Identifiable { let id: String; let from: String; let to: String; let fromSide: String?; let toSide: String?; let label: String? }
    struct Step: Decodable, Hashable { let label: String; let system: String?; let note: String? }
    struct Journey: Decodable, Identifiable { let id: String; let title: String; let subtitle: String?; let steps: [Step] }
    struct Slot: Decodable, Hashable { let days: [Int]; let timePT: String; let label: String; let detail: String?; let `where`: String? }
    struct Zone: Decodable { let title: String }
    struct Control: Decodable { let label: String; let emoji: String? }
    struct Atlas: Decodable { let nodes: [Node]; let edges: [Edge]?; let journeys: [Journey]; let schedule: [Slot]; let zones: [String: Zone]; let controls: [String: Control] }
    @State private var part = 0
    @State private var opened: Node?

    var body: some View {
        Loaded(load: { try await OS.get("atlas", Atlas.self, model: model) }) { a, _ in
            List {
                Picker("Part", selection: $part) { Text("Map").tag(0); Text("Journeys").tag(1); Text("Week").tag(2) }.pickerStyle(.segmented)
                switch part {
                case 0:
                    // the house drawn (his word 11-13: the Atlas was never meant to be text): pl-os's own map, pinch and drag
                    AtlasMap(atlas: a) { opened = $0 }
                        .frame(height: 520)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    ForEach(["desk", "spine", "doors", "world"], id: \.self) { z in
                        Section(a.zones[z]?.title ?? z.capitalized) {
                            ForEach(a.nodes.filter { $0.zone == z }) { n in
                                NavigationLink { node(n, a) } label: {
                                    VStack(alignment: .leading, spacing: 2) { Text(n.label).font(Font.pl(.headline)); if let b = n.blurb { Text(b).font(Font.pl(.caption)).foregroundStyle(.secondary) } }
                                }
                            }
                        }.listRowBackground(OSRowBackground())
                    }
                case 1:
                    ForEach(a.journeys) { j in
                        Section { ForEach(Array(j.steps.enumerated()), id: \.offset) { i, s in
                            HStack(alignment: .top) {
                                Text("\(i + 1)").font(Font.pl(.caption).bold().monospacedDigit()).frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) { Text(s.label); Text([s.system, s.note].compactMap { $0 }.joined(separator: " · ")).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                            }
                        } } header: { Text(j.title) } footer: { if let s = j.subtitle { Text(s) } }.listRowBackground(OSRowBackground())
                    }
                default:
                    ForEach(a.schedule, id: \.self) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(s.label).font(Font.pl(.headline)); Spacer(); Text(s.timePT).font(Font.pl(.caption).monospacedDigit()) }
                            Text(days(s.days)).font(Font.pl(.caption)).foregroundStyle(.secondary)
                            if let d = s.detail { Text(d).font(Font.pl(.callout)) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Atlas")
        .navigationDestination(item: $opened) { n in AtlasNodeSheet(node: n) }
    }

    private func days(_ d: [Int]) -> String {
        d.count == 7 ? "Every day" : d.map { Calendar.current.shortWeekdaySymbols[(($0 % 7) + 7) % 7] }.joined(separator: ", ")
    }

    private func node(_ n: Node, _ a: Atlas) -> some View {
        List {
            if let w = n.what { Section { Text(w) }.listRowBackground(OSRowBackground()) }
            if let does = n.does, !does.isEmpty { Section("What it does") { ForEach(does, id: \.self) { Text($0) } }.listRowBackground(OSRowBackground()) }
            if let u = n.use { Section("How you use it") { Text(u) }.listRowBackground(OSRowBackground()) }
            if let c = n.control, let meta = a.controls[c] { Section("Control") { Text("\(meta.emoji ?? "") \(meta.label)") }.listRowBackground(OSRowBackground()) }
            if let l = n.link, let url = URL(string: l) { Link("Open", destination: url) }
        }
        .navigationTitle(n.label)
    }
}

// MARK: - Codex tool (/codex): anchors, laws, diagnostic, vocabulary, modules, and a private log kept on this phone

struct CodexToolView: View {
    let model: AppModel
    struct Module: Decodable, Identifiable { let name: String; let trigger: String; let lines: [String]; var id: String { name } }
    struct Codex: Decodable { let anchors: [String]; let laws: [String]; let diagnostic: [[String]]; let vocab: [[String]]; let modules: [Module] }
    struct Entry: Codable, Identifiable { var id: String { date }; let date: String; let text: String; let stateWord: String; var contentSource: Bool? = nil }
    @AppStorage("pldev.codexLog") private var logData = Data()
    @State private var anchor = 0
    @State private var entry = ""
    @State private var word = ""
    @State private var filter = ""
    @State private var lawToday = ["", "", ""]
    @State private var frame = ""
    @State private var desire = ["", "", ""]
    @State private var contentSource = false

    private var log: [Entry] { (try? JSONDecoder().decode([Entry].self, from: logData)) ?? [] }

    var body: some View {
        Loaded(load: { try await OS.get("codex", Codex.self, model: model) }) { c, _ in
            List {
                Section {
                    ForEach(Array(c.vocab.enumerated()), id: \.offset) { _, v in
                        HStack(alignment: .firstTextBaseline) {
                            Text(v.first ?? "").foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                            Text(v.dropFirst().joined(separator: " ")).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(Font.pl(.callout))
                    }
                } header: { Text("Vocabulary install: scarcity → sovereign") } footer: { Text("Swap these out, immediately and permanently.") }.listRowBackground(OSRowBackground())
                Section("Anchor") {
                    Text(c.anchors.isEmpty ? "" : c.anchors[anchor % c.anchors.count]).plHand(24)
                    Button("Another", systemImage: "shuffle") { anchor = Int.random(in: 0..<max(c.anchors.count, 1)) }
                }.listRowBackground(OSRowBackground())
                Section {
                    ForEach(Array(c.laws.enumerated()), id: \.offset) { i, law in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(law).plHand(20, relativeTo: .body)
                            if i < 3 { TextField("Which means today…", text: $lawToday[i], axis: .vertical) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The Day's Sovereign Frame").font(Font.pl(.headline))
                        TextField("Today is the [action] that advances [structure].", text: $frame, axis: .vertical)
                    }
                } header: { Text("I · Identity installation") }.listRowBackground(OSRowBackground())
                Section {
                    TextField("The desire statement: can a stranger know, without doubt, when it has arrived?", text: $desire[0], axis: .vertical)
                    TextField("The identity bridge: who is this already the baseline for, and what shows you are them in part?", text: $desire[1], axis: .vertical)
                    TextField("The next architectural step: so obvious it barely needs deciding. Today or this week.", text: $desire[2], axis: .vertical)
                } header: { Text("IV · Desires → architecture") }.listRowBackground(OSRowBackground())
                Section {
                    TextField("One Codex entry, even one sentence. A session without one exists only in working memory.", text: $entry, axis: .vertical).lineLimit(3...8)
                    Toggle("#ContentSource", isOn: $contentSource)
                    TextField("One word for your state", text: $word)
                    Button("Keep it") { save() }.disabled(entry.isEmpty)
                    ForEach(log.prefix(20)) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.text)
                            Text("\(String(e.date.prefix(10)))\(e.stateWord.isEmpty ? "" : " · \(e.stateWord)")\(e.contentSource == true ? " · #ContentSource" : "")").font(Font.pl(.caption)).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("The log") } footer: { Text("Kept on this iPhone only, as the web keeps it in the browser.") }.listRowBackground(OSRowBackground())
                Section("Diagnostic") {
                    TextField("Filter", text: $filter)
                    ForEach(Array(c.diagnostic.enumerated()).filter { filter.isEmpty || $0.element.joined(separator: " ").localizedCaseInsensitiveContains(filter) }, id: \.offset) { _, d in
                        VStack(alignment: .leading, spacing: 2) { ForEach(Array(d.enumerated()), id: \.offset) { i, t in Text(t).font(i == 0 ? .headline : .callout) } }
                    }
                }.listRowBackground(OSRowBackground())
                Section("Modules") {
                    ForEach(c.modules) { m in
                        DisclosureGroup {
                            ForEach(m.lines, id: \.self) { Text($0).font(Font.pl(.callout)) }
                        } label: { VStack(alignment: .leading) { Text(m.name).font(Font.pl(.headline)); Text(m.trigger).font(Font.pl(.caption)).foregroundStyle(.secondary) } }
                    }
                }.listRowBackground(OSRowBackground())
            }
        }
        .navigationTitle("Codex")
    }

    private func save() {
        let e = Entry(date: ISO8601DateFormatter().string(from: .now), text: entry, stateWord: word, contentSource: contentSource ? true : nil)
        logData = (try? JSONEncoder().encode(Array(([e] + log).prefix(200)))) ?? logData
        entry = ""; word = ""; contentSource = false
    }
}

// MARK: - Source interview (/source)

struct SourceInterviewView: View {
    let model: AppModel
    struct Q: Decodable, Identifiable { let id: String; let section: String; let prompt: String }
    struct QSet: Decodable { let sections: [String]; let questions: [Q] }
    @State private var answers: [String: String] = [:]
    @State private var answersLoaded = false

    var body: some View {
        Loaded(load: { try await OS.get("interview", QSet.self, model: model) }) { s, _ in
            List {
                if !answersLoaded {
                    Section { Text("Your saved answers did not load, so answering is closed until they do (it would replace them).").foregroundStyle(.secondary)
                        Button("Try again") { Task { await loadAnswers() } } }.listRowBackground(OSRowBackground())
                }
                ForEach(s.sections, id: \.self) { sec in
                    let qs = s.questions.filter { $0.section == sec }
                    NavigationLink {
                        List(qs) { q in
                            NavigationLink { AnswerView(model: model, q: q, answer: answers[q.id] ?? "") { answers[q.id] = $0 } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(q.prompt).lineLimit(3)
                                    if let a = answers[q.id], !a.isEmpty { Text(a).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(2) }
                                }
                            }
                        }
                        .navigationTitle(sec)
                    } label: {
                        LabeledContent(sec, value: "\(qs.filter { !(answers[$0.id] ?? "").isEmpty }.count) of \(qs.count)")
                    }
                }
            }
        }
        .navigationTitle("Source interview")
        .task { await loadAnswers() }
    }

    private func loadAnswers() async {
        if let a = try? await Console.q("interview", [String: String].self, model: model) { answers = a; answersLoaded = true }
    }

    struct AnswerView: View {
        let model: AppModel
        let q: Q
        @State var answer: String
        let saved: (String) -> Void
        @State private var result: String?

        var body: some View {
            Form {
                Section { Text(q.prompt).font(Font.pl(.headline)) }
                Section { TextEditor(text: $answer).frame(minHeight: 240) }
                Button("Save") { Task { await save() } }
                if let r = result { ResultLine(text: r) }
            }
            .navigationTitle(q.section).navigationBarTitleDisplayMode(.inline)
        }

        private func save() async {
            do { try await Console.post("api/pldev/x/interview", ["question_id": q.id, "section": q.section, "answer": answer], model: model); saved(answer); result = "Saved." }
            catch { result = "Not saved. \(error.localizedDescription)" }
        }
    }
}

// MARK: - Comments (/comments)

struct CommentsView: View {
    let model: AppModel
    struct Item: Decodable, Identifiable { let id: String; let account: String; let post: String; let context: String?; let text: String; let written: String? }
    struct Out: Decodable { let items: [Item] }
    @AppStorage("pldev.commentsDone") private var done = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        Loaded(load: { try await OS.get("comments", Out.self, model: model).items }) { items, _ in
            List {
                if items.isEmpty { ContentUnavailableView("No comment drafts", systemImage: "text.bubble") }
                ForEach(items) { it in
                    let posted = done.split(separator: ",").contains(Substring(it.id))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(it.account).font(Font.pl(.headline)); Spacer(); if posted { Label("Posted", systemImage: "checkmark").font(Font.pl(.caption)).foregroundStyle(.green) } }
                        if let c = it.context { Text(c).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                        Text(it.text).plReading()
                        HStack {
                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = it.text }
                            Button("Open the post", systemImage: "arrow.up.forward.app") { if let u = URL(string: it.post) { openURL(u) } }
                        }
                        .buttonStyle(.bordered).font(Font.pl(.caption))
                    }
                    .opacity(posted ? 0.55 : 1)
                    .swipeActions { Button(posted ? "Not posted" : "Posted") { toggle(it.id) }.tint(.green) }
                }
            }
        }
        .navigationTitle("Comments")
    }

    private func toggle(_ id: String) {
        var s = Set(done.split(separator: ",").map(String.init))
        if s.contains(id) { s.remove(id) } else { s.insert(id) }
        done = s.sorted().joined(separator: ",")
    }
}

// MARK: - Catalog matrix (/catalog)

struct CatalogMatrixView: View {
    let model: AppModel
    struct Colorway: Decodable, Hashable { let colorway: String; let hex: String?; let note: String? }
    struct Cell: Decodable, Hashable { let status: String?; let value: String?; let product: String?; let syncProductId: Int? }
    struct Row: Decodable, Hashable { let printfulId: Int?; let blank: String; let role: String?; let techniques: [String]?; let cells: [Cell] }
    struct Design: Decodable, Identifiable { let design: String; let technique: String?; let colorways: [Colorway]; let rows: [Row]; var id: String { design } }
    struct Matrix: Decodable { let generatedAt: String?; let designs: [Design] }
    @State private var search = ""

    var body: some View {
        Loaded(load: { try await OS.get("matrix", Matrix.self, model: model) }) { m, _ in
            List {
                Section { NavigationLink { CatalogQueueView(model: model) } label: { Label("Build queue", systemImage: "hammer") } }.listRowBackground(OSRowBackground())
                Section {
                    ForEach(m.designs.filter { search.isEmpty || $0.design.localizedCaseInsensitiveContains(search) }) { d in
                        NavigationLink { DesignMatrix(model: model, d: d) } label: {
                            let cells = d.rows.flatMap(\.cells)
                            let built = cells.filter { $0.syncProductId != nil }.count
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.design)
                                Text("\(d.technique ?? "") · \(built) built · \(cells.count - built) open").font(Font.pl(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: { if let g = m.generatedAt { Text("Matrix from \(g).") } }.listRowBackground(OSRowBackground())
            }
            .searchable(text: $search, prompt: "Design")
        }
        .navigationTitle("Catalog")
    }

    struct DesignMatrix: View {
        let model: AppModel
        let d: Design
        @State private var result: String?

        var body: some View {
            List {
                if let r = result { ResultLine(text: r) }
                ForEach(d.rows, id: \.self) { row in
                    Section(row.role ?? row.blank) {
                        ForEach(Array(zip(d.colorways, row.cells).enumerated()), id: \.offset) { _, pair in
                            let (cw, cell) = pair
                            HStack {
                                Circle().fill(Color(hex: cw.hex) ?? .secondary).frame(width: 14, height: 14)
                                Text(cw.colorway)
                                Spacer()
                                if cell.syncProductId != nil { Text(cell.value ?? "Built").foregroundStyle(.secondary) }
                                else { Text(cell.status == "price" ? (cell.value ?? "") : (cell.value ?? "·")).foregroundStyle(.tertiary) }
                            }
                            .font(Font.pl(.callout))
                            .swipeActions { if cell.syncProductId == nil { Button("Queue") { Task { await queue(row, cw) } }.tint(PLTone.house) } }
                        }
                    }.listRowBackground(OSRowBackground())
                }
            }
            .navigationTitle(d.design)
        }

        private func queue(_ row: Row, _ cw: Colorway) async {
            var body: [String: Any] = ["design": d.design, "colorway": cw.colorway, "blank": row.blank, "technique": d.technique ?? ""]
            if let p = row.printfulId { body["printful_product_id"] = p }
            do { try await Console.post("api/catalog-build-queue", body, model: model); result = "\(cw.colorway) \(row.role ?? "") queued for build." }
            catch { result = "Not queued. \(error.localizedDescription)" }
        }
    }
}

extension Color {
    /// "#rrggbb" → a colour; anything else (a gradient string) → nil.
    init?(hex: String?) {
        guard let c = ThemePack.components(hex: hex ?? "") else { return nil }
        self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }
}

// MARK: - Notion: pipeline, content calendar, latest briefing (the Outbound PipelinePanel and Calendar)

struct NotionView: View {
    let model: AppModel
    struct Row: Decodable, Identifiable { let name: String; let meta: String?; let url: String?; let pageId: String?; var id: String { pageId ?? name } }
    struct NState: Decodable { let connected: Bool; let pipeline: [String: Int]; let pipelineTotal: Int; let pipelineRows: [Row]; let content: [Row]; let latestBriefing: String? }
    @State private var result: String?
    @Environment(\.colorScheme) private var scheme

    /// The stages in the order a piece moves through them; a stage Notion adds later falls in after these, by name.
    nonisolated private static var order: [String] { ThemeFeed.list(ThemeFeed.feed?.house?.pipeline) ?? ["Candidates", "Development", "Scheduled", "Published"] }   // config over the air (S353·7b1e)
    private func stages(_ p: [String: Int]) -> [String] {
        Self.order.filter { p[$0] != nil } + p.keys.filter { !Self.order.contains($0) }.sorted()
    }
    private func tone(_ stage: String, in all: [String]) -> Color {
        let tones: [Color] = [PLOS.muted, PLOS.gold, PLOS.ok, PLOS.philosophy, PLOS.warn]
        return tones[(all.firstIndex(of: stage) ?? 0) % tones.count]
    }

    var body: some View {
        Loaded(load: { try await OS.get("notion", NState.self, model: model) }) { s, reload in
            let all = stages(s.pipeline)
            List {
                if !s.connected { PLStateDot(word: "pl-os is not connected to Notion", tint: PLOS.danger, text: PLOS.text(scheme)) }
                if let r = result { ResultLine(text: r) }
                // the stages as one bar: where the pieces sit, at a glance (his ask 11-14)
                Section("Pipeline · \(s.pipelineTotal)") {
                    PLStageBar(stages: all.map { .init(name: $0, count: s.pipeline[$0] ?? 0, tint: tone($0, in: all)) }, text: PLOS.text(scheme), dim: PLOS.dim(scheme))
                        .padding(.vertical, 4)
                }.listRowBackground(OSRowBackground())
                if let b = s.latestBriefing, !b.isEmpty { Section("Latest briefing") { Text(b).plReading() }.listRowBackground(OSRowBackground()) }
                Section {
                    ForEach(s.pipelineRows) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(tone(r.meta ?? "", in: all)).frame(width: 9, height: 9)
                            Text(r.name).frame(maxWidth: .infinity, alignment: .leading)
                            if let m = r.meta, !m.isEmpty { PLChip(word: m, tint: tone(m, in: all)) }
                        }
                            .swipeActions { if let id = r.pageId, r.meta != all.last { Button("Advance") { Task { await advance(id, reload) } }.tint(.blue) } }
                    }
                } header: { Text("In the pipeline") } footer: { Text("Swipe to move a piece to its next stage.") }.listRowBackground(OSRowBackground())
                Section("Content calendar") {
                    ForEach(s.content) { r in
                        if let u = r.url.flatMap(URL.init(string:)) { Link(destination: u) { VStack(alignment: .leading) { Text(r.name); Text(r.meta ?? "").font(Font.pl(.caption)) } } }
                        else { Text(r.name) }
                    }
                }.listRowBackground(OSRowBackground())
            }
        }
        .navigationTitle("Pipeline")
    }

    private func advance(_ id: String, _ reload: () async -> Void) async {
        struct R: Decodable { let from: String?; let to: String? }
        do {
            let r = try JSONDecoder().decode(R.self, from: try await Console.post("api/pipeline/advance", ["page_id": id], model: model))
            result = "Moved \(r.from ?? "") → \(r.to ?? "")."; await reload()
        } catch { result = "Not moved. \(error.localizedDescription)" }
    }
}

// MARK: - Craft room (/craft): the "Wouldn't it be nice" game and archive captions

struct CraftView: View {
    let model: AppModel
    // the web's prompts, word for word (pl-os components/CraftRoom.tsx)
    private static let game = "You write for Psyched Luxuries, a philosophy-first wearable art brand built on a seven-year daily practice. The founder plays 'Wouldn't It Be Nice': he names a desire softly, and you return it as ONE sovereign declaration… present tense, already true, in house voice: declarative, earned certainty, spare and weighted. Grounded in the Three Truths: Prepared for luxury. You are in control of your reality. What persists in the mind becomes your reality. One to three sentences. Never use: excited, honored, blessed, check out, amazing, unique, limited, exclusive, manifest. No exclamation marks. No questions. Output ONLY the declaration."
    private static let caption = "You write Psyched Luxuries social captions: declarative, spare, catalogue-register voice. The piece is one mark in a seven-year unbroken daily practice; the archive is proof of a mind that did not stop. Never use 'excited', 'amazing', 'unique', 'exclusive', 'limited', or the word 'manifest'. No questions, no exclamation marks. Never invent facts: no dimensions, no medium or materials beyond what is given, no provenance, no certificates, no ownership claims. Only the facts provided and the practice itself. Write ONE caption of 1 to 3 short paragraphs. End with the line 'Watch this.' Output ONLY the caption text… no preamble, no quotation marks."

    struct Piece: Decodable, Identifiable, Hashable { let cr: String; let url: String; let thumb: String?; let title: String?; let year: Int?; let medium: String?; let shareable: Bool?; var id: String { cr } }
    struct Manifest: Decodable { let pieces: [Piece] }
    @State private var desire = ""
    @State private var declaration = ""
    @State private var pieces: [Piece] = []
    @State private var picked: Piece?
    @State private var text = ""
    @State private var voice = ""
    @State private var result: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                TextField("…the archive hung in a room with tall windows", text: $desire, axis: .vertical).lineLimit(2...4)
                Button("Say it") { Task { await play() } }.disabled(desire.isEmpty || busy)
                if !declaration.isEmpty {
                    Text(declaration).plHand(26)
                    Button("Capture it") { Task { await capture() } }.disabled(busy)
                }
            } header: { Text("Wouldn't it be nice if…") }
            Section("Caption a piece from the archive") {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(pieces.prefix(60)) { p in
                            Button { picked = p; text = ""; voice = "" } label: {
                                AsyncImage(url: URL(string: p.thumb ?? p.url)) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.12) }
                                    .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 10 * PLStyle.radius, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10 * PLStyle.radius, style: .continuous).stroke(picked == p ? PLTone.house : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(p.title ?? p.cr)
                        }
                    }
                }
                .frame(height: 90)
                if let p = picked {
                    Text([p.title ?? p.cr, p.year.map { "made \($0)" }, p.medium].compactMap { $0 }.joined(separator: ", ")).font(Font.pl(.caption))
                    Button("Write the caption") { Task { await craft(p) } }.disabled(busy)
                }
                if !text.isEmpty {
                    TextEditor(text: $text).frame(minHeight: 160)
                    if !voice.isEmpty { Text(voice).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                    Button("Add to Approvals") { Task { await queue() } }.disabled(busy)
                }
            }
            if let r = result { Section { ResultLine(text: r) } }
        }
        .navigationTitle("Craft")
        .disabled(busy)
        .task {
            if let r = try? await URLSession.shared.data(from: URL(string: "https://assets.psychedluxuries.com/manifest.json")!),
               let m = try? JSONDecoder().decode(Manifest.self, from: r.0) { pieces = m.pieces.filter { $0.shareable != false } }
        }
    }

    private func llm(_ system: String, _ prompt: String) async throws -> String {
        struct R: Decodable { let response: String?; let error: String? }
        let r = try JSONDecoder().decode(R.self, from: try await Console.post("api/llm", ["system": system, "prompt": prompt, "max_tokens": 400], model: model, timeout: 60))
        guard let t = r.response, !t.isEmpty else { throw Console.Problem.refused(r.error ?? "No words came back.") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func play() async {
        busy = true; defer { busy = false }
        do { declaration = try await llm(Self.game, "Wouldn't it be nice if \(desire)") } catch { result = "The room is quiet right now. Try again in a moment." }
    }

    private func capture() async {
        busy = true; defer { busy = false }
        do { try await Console.post("api/pldev/x/intake", ["type": "text", "note": "Wouldn't it be nice if \(desire)\n\n\(declaration)"], model: model); result = "Captured." }
        catch { result = "Not captured. \(error.localizedDescription)" }
    }

    private func craft(_ p: Piece) async {
        busy = true; defer { busy = false }
        let facts = [p.title ?? p.cr, p.year.map { "made \($0)" }, p.medium].compactMap { $0 }.joined(separator: ", ")
        do {
            text = try await llm(Self.caption, "The piece: \(facts) (\(p.cr)). Write the caption.")
            if let d = try? await Console.post("api/voicecheck", ["text": text], model: model) { voice = String(data: d, encoding: .utf8) ?? "" }
        } catch { result = "The room is quiet right now. Try again in a moment." }
    }

    private func queue() async {
        guard let p = picked else { return }
        busy = true; defer { busy = false }
        do { try await Console.post("api/drafts/create", ["id": "craft-\(UUID().uuidString.prefix(8).lowercased())", "caption": text, "media_url": p.url, "platform": "instagram"], model: model); result = "Added. It waits in Approvals." }
        catch { result = "Not added. \(error.localizedDescription)" }
    }
}


/// One node of the Atlas on its own: what it is, what it does, how he uses it.
struct AtlasNodeSheet: View {
    let node: AtlasView.Node
    var body: some View {
        List {
            if let w = node.what { Section { Text(w) }.listRowBackground(OSRowBackground()) }
            if let does = node.does, !does.isEmpty { Section("What it does") { ForEach(does, id: \.self) { Text($0) } }.listRowBackground(OSRowBackground()) }
            if let u = node.use { Section("How you use it") { Text(u) }.listRowBackground(OSRowBackground()) }
            if let l = node.link, let url = URL(string: l) { Link("Open", destination: url) }
        }
        .navigationTitle(node.label).osScreen()
    }
}

/// pl-os's Atlas map drawn natively: every node at its own place and size, the zone's colour on its rim, the edges between the
/// sides they name, labelled when zoomed in. Fits the screen first; pinch to zoom, drag to move, tap a node to open it.
struct AtlasMap: View {
    let atlas: AtlasView.Atlas
    let open: (AtlasView.Node) -> Void
    @State private var zoom: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize = .zero
    @Environment(\.colorScheme) private var scheme

    private static func zoneColor(_ z: String) -> Color {
        switch z {
        case "desk": return PLOS.gold
        case "spine": return Color(hex: 0xa3453f)
        case "doors": return Color(hex: 0x9c8347)
        default: return Color(hex: 0x6e2f2c)
        }
    }

    private struct Frame { let minX: Double; let minY: Double; let w: Double; let h: Double }

    private func frameOf(_ placed: [AtlasView.Node]) -> Frame {
        let minX = placed.map { $0.x ?? 0 }.min() ?? 0, minY = placed.map { $0.y ?? 0 }.min() ?? 0
        let maxX = placed.map { ($0.x ?? 0) + ($0.w ?? 340) }.max() ?? 1, maxY = placed.map { ($0.y ?? 0) + ($0.h ?? 130) }.max() ?? 1
        return Frame(minX: minX, minY: minY, w: maxX - minX + 80, h: maxY - minY + 80)
    }

    private func rect(_ n: AtlasView.Node, _ f: Frame, _ k: CGFloat) -> CGRect {
        CGRect(x: ((n.x ?? 0) - f.minX + 40) * k, y: ((n.y ?? 0) - f.minY + 40) * k, width: (n.w ?? 340) * k, height: (n.h ?? 130) * k)
    }

    private func anchor(_ r: CGRect, _ side: String?) -> CGPoint {
        switch side {
        case "top": return CGPoint(x: r.midX, y: r.minY)
        case "bottom": return CGPoint(x: r.midX, y: r.maxY)
        case "left": return CGPoint(x: r.minX, y: r.midY)
        default: return CGPoint(x: r.maxX, y: r.midY)
        }
    }

    var body: some View {
        let placed = atlas.nodes.filter { $0.x != nil && $0.y != nil }
        let f = frameOf(placed)
        let byId = Dictionary(placed.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        GeometryReader { g in
            let k = min(g.size.width / f.w, g.size.height / f.h) * zoom
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for e in atlas.edges ?? [] {
                        guard let a = byId[e.from], let b = byId[e.to] else { continue }
                        let p0 = anchor(rect(a, f, k), e.fromSide), p1 = anchor(rect(b, f, k), e.toSide)
                        let dx = (p1.x - p0.x) * 0.5, dy = (p1.y - p0.y) * 0.5
                        let vertical0 = e.fromSide == "top" || e.fromSide == "bottom", vertical1 = e.toSide == "top" || e.toSide == "bottom"
                        let c0 = vertical0 ? CGPoint(x: p0.x, y: p0.y + dy) : CGPoint(x: p0.x + dx, y: p0.y)
                        let c1 = vertical1 ? CGPoint(x: p1.x, y: p1.y - dy) : CGPoint(x: p1.x - dx, y: p1.y)
                        var path = Path()
                        path.move(to: p0)
                        path.addCurve(to: p1, control1: c0, control2: c1)
                        ctx.stroke(path, with: .color(PLOS.goldDim(scheme).opacity(0.7)), style: StrokeStyle(lineWidth: max(0.8, 1.6 * zoom), dash: [4 * zoom, 3 * zoom]))
                        if let l = e.label, zoom > 1.6 {
                            ctx.draw(Text(l).font(Font.pl(size: 9 * min(zoom, 2.5), design: .monospaced)).foregroundStyle(PLOS.dim(scheme)),
                                     at: CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2))
                        }
                    }
                }
                ForEach(placed) { n in
                    let r = rect(n, f, k)
                    let shape = RoundedRectangle(cornerRadius: 10 * max(k, 0.3), style: .continuous)
                    Button { open(n) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.label).font(Font.pl(size: max(5, 15 * k), weight: .semibold, design: .monospaced)).foregroundStyle(PLOS.text(scheme)).lineLimit(2).minimumScaleFactor(0.5)
                            if let b = n.blurb, k > 0.25 { Text(b).font(Font.pl(size: max(4, 11 * k))).foregroundStyle(PLOS.dim(scheme)).lineLimit(3) }
                        }
                        .padding(6 * k)
                        .frame(width: r.width, height: r.height, alignment: .topLeading)
                        .background(PLOS.surface(scheme).opacity(0.45), in: shape)
                        .plGlass(in: shape)
                        .overlay { shape.strokeBorder(Self.zoneColor(n.zone), lineWidth: 1.2) }
                    }
                    .buttonStyle(.plain)
                    .position(x: r.midX, y: r.midY)
                    .accessibilityLabel(n.label)
                }
            }
            .frame(width: f.w * k, height: f.h * k, alignment: .topLeading)
            .offset(pan)
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(MagnifyGesture().onChanged { zoom = min(max(base * $0.magnification, 1), 8) }.onEnded { _ in base = zoom })
            .simultaneousGesture(DragGesture().onChanged { pan = CGSize(width: panBase.width + $0.translation.width, height: panBase.height + $0.translation.height) }.onEnded { _ in panBase = pan })
            .onTapGesture(count: 2) { withAnimation(.snappy) { zoom = 1; base = 1; pan = .zero; panBase = .zero } }
        }
        .background(PLOS.bg(scheme).opacity(0.5), in: RoundedRectangle(cornerRadius: PLOS.radius, style: .continuous))
        .overlay(alignment: .bottomTrailing) { Text("pinch · drag · double-tap to fit").osEyebrow(8).foregroundStyle(PLOS.goldDim(scheme)).padding(10) }
    }
}
