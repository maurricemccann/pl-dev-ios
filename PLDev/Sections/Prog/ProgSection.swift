import SwiftUI
import UserNotifications

/// PL Prog (S354·3f9c, his ask 11-26): the R1 Linux he learns on, taught on the phone. Four tracks (Get in, Linux, Code,
/// Pieces) from `prog.json`, built by `C:\R1\learn\make_prog.py` from the same files the R1 has, so `learn 3` there and
/// Code > 3 here show the same code. Every command and code block copies (paste into Easy SSH); a Done tick stays on the
/// phone. Over the air at `pldev/prog.json` like PL Prod's lessons. Spec: vault Plans/SPEC - PL PROG ON PL DEV (S354).
@MainActor enum ProgSection: PLSection {
    static let manifest = SectionManifest(id: "prog", title: "PL Prog", symbol: "terminal")
    static let state = ProgModel()

    static func makeRoot(model: AppModel) -> AnyView { AnyView(ProgView(state: state, model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }
}

struct ProgLesson: Decodable, Identifiable, Hashable {
    let id, title, text, code, image: String
    let run: [String]
}
struct ProgTrack: Decodable, Identifiable, Hashable {
    let id, title, sub: String
    let lessons: [ProgLesson]
}
private struct ProgFile: Decodable { let v: Int; let tracks: [ProgTrack] }

@MainActor @Observable final class ProgModel {
    private(set) var tracks: [ProgTrack] = []
    private(set) var loadError: String?
    private(set) var done: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "prog.done") ?? [])

    /// The fetched copy (ThemeFeed, `pldev/prog.json`) when it reads, else the bundled one.
    init() {
        let url = Bundle.main.url(forResource: "prog", withExtension: "json")
            ?? Bundle.main.url(forResource: "prog", withExtension: "json", subdirectory: "Prog")
        guard let f = ThemeFeed.extra("prog.json").flatMap({ Self.decode($0) }) ?? url.flatMap({ try? Data(contentsOf: $0) }).flatMap({ Self.decode($0) }) else {
            loadError = "The lessons are missing from this build."; return
        }
        tracks = f.tracks
    }
    nonisolated private static func decode(_ data: Data) -> ProgFile? {
        guard let f = try? JSONDecoder().decode(ProgFile.self, from: data), f.v == 1, !f.tracks.isEmpty else { return nil }
        return f
    }
    nonisolated static func valid(_ data: Data) -> Bool { decode(data) != nil }

    func toggle(_ id: String) {
        if done.contains(id) { done.remove(id) } else { done.insert(id) }
        UserDefaults.standard.set(Array(done), forKey: "prog.done")
    }
    func count(_ t: ProgTrack) -> Int { t.lessons.filter { done.contains($0.id) }.count }
}

struct ProgView: View {
    @Bindable var state: ProgModel
    let model: AppModel
    @State private var term = ProgTerm.shared
    @State private var terminal = false
    var body: some View {
        List { Group {
            if let e = state.loadError { ContentUnavailableView("No lessons", systemImage: "terminal", description: Text(e)) }
            // 12-06 his ask: open on something to do; the next lesson not yet done leads
            if let t = state.tracks.first(where: { state.count($0) < $0.lessons.count }), let l = t.lessons.first(where: { !state.done.contains($0.id) }) {
                Section("Next lesson") {
                    NavigationLink { ProgLessonView(state: state, model: model, lesson: l).osScreen() } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l.title).font(Font.pl(.headline))
                            Text("\(t.title) · \(state.count(t) + 1) of \(t.lessons.count)").font(Font.pl(.subheadline)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                ForEach(state.tracks) { t in
                    NavigationLink { ProgTrackView(state: state, model: model, track: t).osScreen() } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.title).font(Font.pl(.headline))
                            Text("\(t.sub) · \(state.count(t)) of \(t.lessons.count) done").font(Font.pl(.subheadline)).foregroundStyle(.secondary)
                        }
                    }
                    // the row is its own progress bar (his ask 11-28): the accent fills from the left as lessons get done
                    .listRowBackground(PLRowGround().overlay(alignment: .leading) {
                        GeometryReader { g in
                            PLTone.accent.opacity(0.28)
                                .frame(width: g.size.width * (t.lessons.isEmpty ? 0 : CGFloat(state.count(t)) / CGFloat(t.lessons.count)))
                        }
                    })
                }
            } footer: {
                Text("Everything here runs on your R1: in Termux on the R1, Easy SSH on the iPhone, or the desktop on the iPad.").font(Font.pl(.footnote))
            }
        }.listRowBackground(PLRowGround()) }
        .navigationTitle("PL Prog")
        .toolbar { Button { terminal = true } label: { Label("Terminal", systemImage: "terminal") } }
        .navigationDestination(isPresented: $terminal) { ProgTerminalPane(hud: true).navigationTitle("Terminal").toolbar(.hidden, for: .navigationBar).osScreen() }
        .onAppear { if term.openNext { term.openNext = false; terminal = true } }
    }
}

struct ProgTrackView: View {
    @Bindable var state: ProgModel
    let model: AppModel
    let track: ProgTrack
    var body: some View {
        List { Group {
            ForEach(track.lessons) { l in
                NavigationLink { ProgLessonView(state: state, model: model, lesson: l).osScreen() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: state.done.contains(l.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(state.done.contains(l.id) ? Color.accentColor : .secondary)
                            .accessibilityLabel(state.done.contains(l.id) ? "Done" : "Not done")
                        Text(l.title).font(Font.pl(.body))
                    }
                }
            }
        }.listRowBackground(PLRowGround()) }
        .plScreenTitle(track.title)
    }
}

struct ProgLessonView: View {
    @Bindable var state: ProgModel
    let model: AppModel
    let lesson: ProgLesson
    @State private var copied = 0
    @State private var terminal = false
    @State private var term = ProgTerm.shared
    @State private var asking = false   // the Ask sheet (S356)
    @State private var cardPack: PackKey?   // a lesson first marked done earns a card pack (his ask 11-27)

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                lessonBody
                if terminal {
                    Divider()
                    ProgTerminalPane().frame(height: max(220, geo.size.height * 0.55))
                }
            }
        }
        .plScreenTitle(lesson.title)
        .toolbar {
            Button { asking = true } label: { Label("Ask", systemImage: "questionmark.bubble") }
            Button { terminal.toggle() } label: { Label(terminal ? "Hide terminal" : "Terminal", systemImage: "terminal") }
        }
        .sensoryFeedback(PLHaptic.select, trigger: copied)
        .earnsPack($cardPack)
        .sheet(isPresented: $asking) { ProgAskSheet(model: model, lesson: lesson) }
    }

    private var lessonBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(lesson.title).font(Font.pl(.title2).bold())
                if !lesson.image.isEmpty, let u = URL(string: lesson.image) {
                    AsyncImage(url: u) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10))
                        case .failure: Text("The picture did not load. Run the piece to make your own.").font(Font.pl(.footnote)).foregroundStyle(.secondary)
                        default: ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                        }
                    }
                    .accessibilityLabel("What \(lesson.title) makes")
                }
                // code between ``` lines shows as code: monospaced, never wrapped (his 11-28 screenshot: a wrapped line read as two and he typed two)
                ForEach(Array(Self.parts(lesson.text).enumerated()), id: \.offset) { _, p in
                    if p.code { codeBlock(p.text) } else { Text(p.text).font(Font.pl(.body)) }
                }
                if !lesson.run.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("TYPE").font(Font.pl(.caption)).foregroundStyle(Color.accentColor)
                        ForEach(lesson.run, id: \.self) { cmd in copyRow(cmd) }
                    }
                }
                if !lesson.code.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("THE CODE").font(Font.pl(.caption)).foregroundStyle(Color.accentColor)
                            Spacer()
                            Button { copy(lesson.code) } label: { Label("Copy all", systemImage: "doc.on.doc") }
                                .buttonStyle(.bordered).frame(minHeight: 44)
                        }
                        ScrollView(.horizontal) {
                            Text(ProgSyntax.styled(lesson.code)).font(ProgSyntax.font(13)).textSelection(.enabled).padding(12)
                        }
                        .background(ProgSyntax.ground.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                Button {
                    state.toggle(lesson.id)
                    if state.done.contains(lesson.id) { cardPack = PackEarn.fresh("prog-\(lesson.id)") }
                } label: {
                    Label(state.done.contains(lesson.id) ? "Done" : "Mark done",
                          systemImage: state.done.contains(lesson.id) ? "checkmark.circle.fill" : "circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    private func copyRow(_ cmd: String) -> some View {
        let live = terminal && term.state == .connected
        return Button { copy(cmd); if live { term.type(cmd) } } label: {
            HStack {
                Text(ProgSyntax.styled(cmd)).font(ProgSyntax.font()).lineLimit(2)
                Spacer()
                Image(systemName: live ? "arrow.down.to.line" : "doc.on.doc").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(ProgSyntax.ground.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityLabel(live ? "Type \(cmd) in the terminal" : "Copy \(cmd)")
    }

    private func copy(_ s: String) { UIPasteboard.general.string = s; copied += 1 }

    /// The lesson text split at ``` lines into prose and code, in order.
    static func parts(_ text: String) -> [(code: Bool, text: String)] {
        var out: [(code: Bool, text: String)] = [], buf: [Substring] = [], inCode = false
        func flush() {
            let s = buf.joined(separator: "\n")
            if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append((inCode, inCode ? s : s.trimmingCharacters(in: .newlines))) }
            buf = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { flush(); inCode.toggle() } else { buf.append(line) }
        }
        flush()
        return out
    }

    /// One block of code exactly as it is typed: line by line, scrolled sideways rather than wrapped. A tap copies it.
    private func codeBlock(_ code: String) -> some View {
        Button { copy(code) } label: {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(ProgSyntax.styled(code)).font(ProgSyntax.font())
                    .fixedSize(horizontal: true, vertical: false).multilineTextAlignment(.leading).padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ProgSyntax.ground.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topTrailing) { Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(.secondary).padding(8) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy this code")
    }
}
