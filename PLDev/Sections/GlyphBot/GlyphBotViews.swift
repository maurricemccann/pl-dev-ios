import AVFoundation
import SwiftUI
import TipKit
import UserNotifications

// MARK: - Ask: the Oracle, offline-first (the web room's twin)

/// Reveals text a couple of characters at a time, as the web room does. Instant when Reduce Motion is on.
struct TypewriterText: View {
    let text: String
    let animate: Bool
    var onDone: (() -> Void)? = nil
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(animate && !reduceMotion ? String(text.prefix(shown)) : text)
            .plReading().textSelection(.enabled)
            .task(id: text) {
                guard animate, !reduceMotion else { return }
                shown = 0
                while shown < text.count, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(15))
                    shown = min(text.count, shown + 2)
                }
                if !Task.isCancelled { onDone?() }
            }
    }
}

struct AskTab: View {
    @Environment(\.colorScheme) private var scheme
    let model: AppModel
    @Bindable var state: GlyphBotModel
    private let store = GlyphBotStore.shared
    private let net = GlyphBotNet.shared
    private let voice = GlyphBotVoice.shared
    @State private var text = ""
    @State private var loading = false
    @State private var typingID: String?
    @State private var sourcesFor: GlyphTurn?
    @State private var note: String?
    @State private var sent = 0
    @State private var say = SayItModel()   // the Practice app's dictation holder: speak the question (12-06)
    @State private var recalled: [GlyphBot.Recalled] = []   // his own answers that touch the last question (Reflection, his pick 12-06)
    @State private var recallOpen: GlyphBot.Recalled?

    private var thread: [GlyphTurn] { Array(store.turns.prefix(30).reversed()) }

    private var face: GlyphTurn? { thread.last { !$0.answer.isEmpty } }
    private var history: [GlyphTurn] { thread.filter { $0.id != face?.id } }

    var body: some View {
        VStack(spacing: 0) {
            stage
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        status
                        TipView(AnswerHoldTip())
                        if thread.isEmpty { starters }   // an empty Ask tab offers a way in (12-06, Gemini's read of his phone)
                        ForEach(history) { t in
                            GlyphUserBubble(text: t.question).id("\(t.id)-q")
                            if !t.answer.isEmpty {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        GlyphBubble(mine: false) { Text(t.answer).font(SiteFont.body(15)).foregroundStyle(Bone.inkSoft(scheme)).lineSpacing(4).textSelection(.enabled) }
                                        Text(GlyphBot.viaWords(t.via)).font(SiteFont.body(11, relativeTo: .caption)).foregroundStyle(Bone.inkSoft(scheme))
                                    }
                                    Spacer(minLength: 40)
                                }
                                .id(t.id)
                                .contextMenu { turnMenu(t) }
                            }
                        }
                        if let f = face { GlyphUserBubble(text: f.question).id("\(f.id)-q") }
                        if !recalled.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("From your sittings").siteLabel(11)
                                ForEach(recalled) { r in
                                    Button { recallOpen = r } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text(Date.pl(r.at).map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "").font(SiteFont.body(12)).monospacedDigit().foregroundStyle(Bone.gold)
                                            Text(r.answer).font(SiteFont.body(14)).foregroundStyle(Bone.ink(scheme)).lineLimit(2).multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(Bone.inkSoft(scheme))
                                        }
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).accessibilityHint("Opens that answer")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                        }
                        if let note { Text(note).font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16)
                }
                .onChange(of: store.turns.first?.answer) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: loading) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask the practice", text: $text, prompt: Text(net.online ? "Ask the practice" : "Offline: answering from memory").foregroundStyle(Bone.inkSoft(scheme)), axis: .vertical).lineLimit(1...4).siteField()
                if CaptureDictation.available {
                    Button { Task { if say.listening { say.stop() } else { await say.start() } } } label: {
                        Image(systemName: say.listening ? "mic.circle.fill" : "mic.circle").font(Font.pl(.largeTitle)).foregroundStyle(Bone.gold).frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(say.listening ? "Stop listening" : "Ask by voice")
                }
                Button { Task { await ask() } } label: { Image(systemName: "arrow.up.circle.fill").font(Font.pl(.largeTitle)).foregroundStyle(Bone.gold).frame(minWidth: 44, minHeight: 44) }
                    .disabled(loading || text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Ask")
            }
            .padding(.horizontal, 20).padding(.vertical, 10).background(Bone.ground(scheme)).overlay(alignment: .top) { SiteRule() }
        }
        .background { SiteGround() }
        .sensoryFeedback(PLHaptic.select, trigger: sent)
        .sheet(item: $sourcesFor) { t in SourcesSheet(turn: t) }
        .sheet(item: $recallOpen) { r in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let q = r.question { Text(q).font(SiteFont.body(15)).foregroundStyle(Bone.inkSoft(scheme)) }
                        Text(r.answer).font(SiteFont.body(17)).foregroundStyle(Bone.ink(scheme)).lineSpacing(5).textSelection(.enabled)
                        HStack { if let d = r.domain { Text(GlyphBot.domainTitle(d)) }; Ago(text: r.at) }.font(Font.pl(.caption)).foregroundStyle(.secondary)
                        Button("Go deeper on this") {
                            recallOpen = nil; state.tab = .sit
                            Task { await state.sitting.begin(model: model, opener: GlyphBot.Opener(deeperQ: r.question, deeperA: r.answer)) }
                        }
                        .buttonStyle(SitePill(gold: true))
                    }
                    .padding(20)
                }
                .background { SiteGround() }
                .navigationTitle("Your answer").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { recallOpen = nil } } }
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: say.heard) { _, h in if !h.isEmpty { text = h } }
        .onChange(of: say.note) { _, n in if let n { note = n } }
        .onDisappear { voice.stop(); say.stop() }
    }

    /// Three questions drawn from the doors he has answered most, so the first ask is one tap.
    private var starters: some View {
        let cov = state.interview?.coverage ?? [:]
        let top = GlyphBot.domains.filter { (cov[$0] ?? 0) > 0 }.sorted { (cov[$0] ?? 0) > (cov[$1] ?? 0) }.prefix(3)
        let asks = top.isEmpty ? ["What do the Three Truths say?", "What is a seed?", "Why the curve?"] : top.map { "What have I said about \(GlyphBot.domainTitle($0).lowercased())?" }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Start with").font(SiteFont.body(11, relativeTo: .caption)).textCase(.uppercase).tracking(3.3).foregroundStyle(Bone.inkSoft(scheme))
            ForEach(asks, id: \.self) { q in
                Button { text = q; Task { await ask() } } label: {
                    Text(q).font(SiteFont.body(15)).foregroundStyle(Bone.ink(scheme)).multilineTextAlignment(.leading)
                        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Bone.goldDim))
                }
                .buttonStyle(.plain).disabled(loading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        .task { if state.interview == nil { await state.loadState(model: model) } }
    }

    /// The stage: GlyphGuy seated at the left, the latest answer in his bubble (the web room's top block).
    private var stage: some View {
        HStack(alignment: .top, spacing: 8) {
            GlyphStageFigure(speaking: typingID != nil)
                .frame(width: 112, height: 176)
            Group {
                if let f = face {
                    GlyphStageBubble(text: f.answer, sources: f.passages, loading: loading, typing: typingID == f.id, onDone: { typingID = nil })
                        .contextMenu { turnMenu(f) }
                } else {
                    GlyphStageBubble(text: "Ask. I answer from the practice.", sources: [], loading: loading, typing: false, onDone: nil)
                }
            }
            .padding(.top, 32)
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    @ViewBuilder private func turnMenu(_ t: GlyphTurn) -> some View {
        if !t.passages.isEmpty { Button("Sources", systemImage: "doc.text.magnifyingglass") { sourcesFor = t } }
        if GlyphBot.interviewReady(model) { Button("Hear it", systemImage: "speaker.wave.2") { Task { note = await voice.speak(t.answer, model: model) } } }
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = t.answer }
    }

    private var status: some View {
        HStack(spacing: 6) {
            if !net.online {   // online is already shown in the header; said once (11-13)
                Image(systemName: "circle.dotted").font(Font.pl(.caption2)).foregroundStyle(Bone.amber)
                Text("Offline: answering from memory").font(Font.pl(.caption)).foregroundStyle(.secondary)
            }
            Spacer()
            if store.unsynced.count > 0 {
                SiteAction(title: "\(store.unsynced.count) to sync") { Task { await store.flush(model: model); state.publish() } }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The question is kept the instant it is asked, so an offline turn still persists; the answer fills in after.
    private func ask() async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !loading else { return }
        text = ""; loading = true; note = nil; defer { loading = false }
        var turn = GlyphTurn(id: UUID().uuidString, question: q, answer: "", via: "", passages: [], askedAt: ISO8601DateFormatter().string(from: .now), synced: false)
        store.save(turn); sent += 1
        if net.online, let r = try? await GlyphBot.ask(q, model: model), !r.answer.isEmpty {
            turn.answer = r.answer; turn.via = r.via; turn.passages = r.passages
        } else {
            let hit = store.cached(for: q)
            let why = net.online ? "the Oracle did not answer" : "offline"   // online but refused is not "offline"
            if hit == nil, let local = await PLIntelligence.glyphAnswer(question: q, turns: store.turns) {   // apple lane: Apple Intelligence, from the record only
                turn.answer = local; turn.via = "on-device · \(why)"
            } else {
                turn.answer = hit?.answer ?? GlyphDoctrine.pick(q)
                turn.via = hit == nil ? "doctrine · \(why)" : "cached · \(why)"
            }
        }
        store.save(turn); typingID = turn.id
        recalled = net.online && GlyphBot.interviewReady(model) ? ((try? await GlyphBot.recall(q, model: model)) ?? []) : []
        await store.flush(model: model); state.publish()
    }
}

struct SourcesSheet: View {
    let turn: GlyphTurn
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(turn.passages, id: \.self) { p in
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.source.isEmpty ? "A passage" : p.source.replacingOccurrences(of: "-", with: " ").capitalized).font(Font.pl(.headline))
                    Text(p.text).font(Font.pl(.callout)).foregroundStyle(.secondary).lineLimit(8)
                }
                .listRowBackground(PLRowGround())
            }
            .glyphList()
            .overlay { if turn.passages.isEmpty { ContentUnavailableView("No sources", systemImage: "doc.text", description: Text("This answer came from memory or the bundled doctrine.")) } }
            .navigationTitle("Sources").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

// MARK: - Sit: the interviewer

@MainActor @Observable final class SittingModel {
    enum Mode: String, CaseIterable, Identifiable {
        case interview, mastermind   // free talk merged into the interview (his ask 12-06): one conversation that asks and follows
        var id: String { rawValue }
        var title: String { switch self { case .interview: "Conversation"; case .mastermind: "Mastermind" } }
    }
    struct Line: Identifiable { let id = UUID(); let mine: Bool; let text: String; let seat: String?; var domain: String? = nil; var choices: [String] = [] }

    var mode: Mode = .interview
    var domain = ""                   // empty: GlyphBot chooses
    var settings = GlyphBot.Settings()
    var walk = false                  // this sitting walks the 501 in order (its own door, 12-06)
    var opener: GlyphBot.Opener?      // his pick for how this sitting opens; sent with the first turn only (12-06)
    var pieceImage: URL?              // the archive piece the sitting opened on, shown over the questions
    var pieceTitle: String?
    var lines: [Line] = []
    var sid: Int?
    var started: Date?
    var answers = 0
    var busy = false
    var done = false
    var error: String?
    var draft = ""                    // his answer; it stays here when a send fails

    /// A sitting saved on this phone that is still recent enough to continue (`SittingFreshness`), and when it was left.
    /// Stored, so the setup screen redraws the moment an old one is cleared.
    var savedSitting = false
    var savedAt: Date?

    var active: Bool { started != nil }

    init() { refreshSaved() }

    private static let savedKeys = ["glyphbot.sid", "glyphbot.lastQ", "glyphbot.lastSeat", "glyphbot.mode", "glyphbot.at"]

    /// Reads what is saved. The server opens a new sitting only when no session id is sent and closes one only at the monthly
    /// budget, so a saved id alone would resume the question he left a month ago (his 11-24). One that is not recent is cleared
    /// here, so the next sitting begins fresh and the newest queued questions come up.
    func refreshSaved() {
        let d = UserDefaults.standard
        let has = d.integer(forKey: "glyphbot.sid") > 0 && !(d.string(forKey: "glyphbot.lastQ") ?? "").isEmpty
        let at = (d.object(forKey: "glyphbot.at") as? Double).map { Date(timeIntervalSince1970: $0) }
        if has, !SittingFreshness.isFresh(savedAt: at) { clearSaved(); return }
        savedSitting = has; savedAt = has ? at : nil
    }

    private func clearSaved() {
        Self.savedKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        savedSitting = false; savedAt = nil
    }

    func begin(model: AppModel, walk: Bool = false, opener: GlyphBot.Opener? = nil, pieceImage: URL? = nil, pieceTitle: String? = nil) async {
        self.walk = walk; self.opener = opener; self.pieceImage = pieceImage; self.pieceTitle = pieceTitle
        if opener != nil { mode = .interview }
        clearSaved()   // "Start a new sitting" means new: nothing of the last one is offered or sent
        lines = []; sid = nil; answers = 0; done = false; error = nil; draft = ""
        started = Date()
        SittingLive.start(mode: mode.title, started: started ?? .now)
        guard mode == .interview else { return }   // mastermind: he speaks first
        await ask("[open]", visible: false, model: model)
    }

    func resume() {
        let d = UserDefaults.standard
        sid = d.integer(forKey: "glyphbot.sid"); started = Date(); answers = 0; done = false; error = nil; draft = ""
        mode = Mode(rawValue: d.string(forKey: "glyphbot.mode") ?? "") ?? .interview
        lines = [Line(mine: false, text: d.string(forKey: "glyphbot.lastQ") ?? "", seat: d.string(forKey: "glyphbot.lastSeat"))]
        SittingLive.start(mode: mode.title, started: started ?? .now)
    }

    /// The one call site of an answer. It runs only from the Send button.
    func send(model: AppModel) async {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        draft = ""
        await ask(t, visible: true, model: model)
    }

    /// A tapped choice (12-08): sent marked "Picked:", because the words are GlyphBot's, not his; the next question asks why.
    func pick(_ choice: String, model: AppModel) async {
        guard !busy else { return }
        await ask("Picked: \(choice)", visible: true, model: model)
    }

    private func ask(_ text: String, visible: Bool, model: AppModel) async {
        busy = true; error = nil; defer { busy = false }
        let mineLine = Line(mine: true, text: text, seat: nil)
        if visible { lines.append(mineLine) }
        do {
            let dom: String? = mode != .interview ? (sid == nil ? mode.rawValue : nil) : (sid == nil && !domain.isEmpty ? domain : nil)
            var engine = settings
            InterviewPrefs.apply(to: &engine)   // model, adventure, reply length and the bank, from Voice and answers
            if walk { engine.bank = "walk" }
            let r = try await GlyphBot.turn(session: sid, text: text, domain: dom, settings: engine, model: model, context: mode == .mastermind ? GateStore.shared.summary : nil,
                                            opener: text == "[open]" ? opener : nil)
            if text == "[open]" { opener = nil }
            sid = r.session_id ?? sid
            if visible { answers += 1 }
            done = r.done == true
            if let q = r.reply, !q.isEmpty {
                lines.append(Line(mine: false, text: q, seat: r.seat, domain: r.domain, choices: r.choices ?? []))
                let d = UserDefaults.standard
                d.set(sid ?? 0, forKey: "glyphbot.sid"); d.set(q, forKey: "glyphbot.lastQ"); d.set(r.seat ?? "", forKey: "glyphbot.lastSeat"); d.set(mode.rawValue, forKey: "glyphbot.mode")
                d.set(Date().timeIntervalSince1970, forKey: "glyphbot.at")   // when he left off: a sitting is continued only while this is recent
            }
            await SittingLive.update(answers: answers, seat: GlyphBot.seatTitle(r.seat))
            if done { await end() }
        } catch {
            if visible { lines.removeAll { $0.id == mineLine.id }; draft = text }   // nothing lost: the answer is back in the box
            self.error = "Not sent. \(plainSentence(error)) Your answer is still in the box."
        }
    }

    func end() async {
        await SittingLive.stop()
        if done { clearSaved() }
        started = nil
        refreshSaved()
    }
}

struct SitTab: View {
    @Environment(\.colorScheme) private var scheme
    let model: AppModel
    @Bindable var state: GlyphBotModel
    @Bindable var sitting: SittingModel
    private let voice = GlyphBotVoice.shared
    @State private var note: String?
    @State private var talk = InterviewTalk()
    @FocusState private var answering: Bool   // the keyboard is up for the answer box
    @State private var opened = false          // the first visit opened a sitting already; ending one shows the setup, not another
    @State private var showDoors = false       // the subject tag on a question opens the Doors and the 501 (12-06)
    @State private var showPick = false        // pick a bank question yourself (12-06, Remento's "pick the questions")
    @State private var pieceNote: String?

    var body: some View {
        Group {
            if !GlyphBot.interviewReady(model) {
                SiteEmpty(title: "The interviewer needs its key", detail: "Your config has no key named interview. Add it to the config file and load it again.")
            } else if sitting.active { thread } else { setup }
        }
        .sensoryFeedback(PLHaptic.select, trigger: sitting.lines.count)
        .sheet(isPresented: $state.showSettings) { settingsPanel }
        .sheet(isPresented: $showDoors) { doorsPanel }
        .sheet(isPresented: $showPick) {
            PickQuestionSheet(model: model) { q in Task { await sitting.begin(model: model, opener: GlyphBot.Opener(bankID: q.id)) } }
        }
        // 12-06 research (Claude's app): voice is its own full screen; Done returns to typing
        .fullScreenCover(isPresented: Binding(get: { talk.on && sitting.active }, set: { if !$0 { talk.setOn(false) } })) { voiceScreen }
        .onAppear {
            sitting.refreshSaved()
            // 12-06 his ask: open on a question already asked. A recent sitting picks up where it left off (no server call);
            // otherwise a new conversation opens. Once per visit, so ending a sitting leaves him on the setup.
            guard !opened, !sitting.active, GlyphBot.interviewReady(model) else { return }
            opened = true
            if sitting.savedSitting { sitting.resume() } else if sitting.mode == .interview { Task { await sitting.begin(model: model) } }
        }
        .onDisappear { voice.stop(); talk.stopAll() }
        .onChange(of: sitting.lines.count) { _, _ in
            // Voice: each question the interviewer asks is spoken aloud in an Apple voice, then it listens (hands free) or waits for the held gold.
            guard talk.on, sitting.active, !sitting.done, let last = sitting.lines.last, !last.mine else { return }
            talk.speak(last.text) { heard in answerByVoice(heard) }
        }
        .onChange(of: sitting.error) { _, e in if talk.on, let e { talk.idle(e) } }
        .onChange(of: sitting.active) { _, a in if !a { talk.stopAll() } }
    }

    private var modeIndex: Binding<Int> {
        Binding(get: { SittingModel.Mode.allCases.firstIndex(of: sitting.mode) ?? 0 }, set: { sitting.mode = SittingModel.Mode.allCases[$0] })
    }

    // MARK: panels (12-06): settings, the doors, the voice screen

    private var settingsPanel: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlyphUsageRow(model: model)
                    if sitting.mode == .interview { thisSitting.tint(Bone.gold) }
                    voiceCard
                }
                .padding(20).padding(.bottom, 32)   // the Voice note never clips at the sheet's edge
            }
            .background { SiteGround() }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { state.showSettings = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var doorsPanel: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let b = state.interview?.bank, (b.total ?? 0) > 0 { bankCard(b) }
                    doors
                    Text("A door starts a new sitting on that subject.").siteBody(13)
                }
                .padding(20)
            }
            .background { SiteGround() }
            .navigationTitle("Doors").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDoors = false } } }
            .onChange(of: sitting.started) { _, _ in showDoors = false }   // a door was taken
        }
        .presentationDetents([.medium, .large])
    }

    /// Only the question, the gold, what it hears, and Done.
    private var voiceScreen: some View {
        VStack(spacing: 24) {
            Spacer()
            if let q = sitting.lines.last(where: { !$0.mine }) {
                Text(q.text).font(SiteFont.display(26)).foregroundStyle(Bone.ink(scheme)).multilineTextAlignment(.center).lineSpacing(6)
                    .minimumScaleFactor(0.6)
            }
            if sitting.busy { PLThinkingOrb(size: 34) }
            Spacer()
            Text(talk.heard.isEmpty ? " " : talk.heard).font(SiteFont.body(17)).foregroundStyle(Bone.inkSoft(scheme)).multilineTextAlignment(.center).lineLimit(5)
            // Rosebud's bar with his curve hero where the waveform was (his pick 12-06): X leaves voice, the curves are the press, check sends now
            HStack(spacing: 16) {
                Button { talk.setOn(false) } label: { Image(systemName: "xmark").font(Font.pl(.title3).weight(.semibold)).frame(width: 52, height: 52).background(Circle().strokeBorder(Bone.line(scheme))) }
                    .buttonStyle(.plain).foregroundStyle(Bone.inkSoft(scheme)).accessibilityLabel("Stop voice")
                InterviewOrb(talk: talk)
                Button { Task { await talk.tap() } } label: { Image(systemName: "checkmark").font(Font.pl(.title3).weight(.bold)).frame(width: 52, height: 52).background(Circle().fill(Bone.gold)) }
                    .buttonStyle(.plain).foregroundStyle(.black.opacity(0.8)).disabled(talk.phase != .listening).accessibilityLabel("Send now")
            }
            Text(talk.statusLine).font(SiteFont.body(11, relativeTo: .caption, weight: .medium)).textCase(.uppercase).tracking(2.4)
                .foregroundStyle(talk.note == nil ? Bone.inkSoft(scheme) : Color(hex: 0xe08a8a))
            if sitting.done { Text("The sitting is over: \(sitting.answers) answer\(sitting.answers == 1 ? "" : "s"), kept word for word.").siteBody(13) }
        }
        .padding(24)
        .background { SiteGround().ignoresSafeArea() }
    }

    // MARK: setup: the page opens like the Congregation's, then the cards

    private var setup: some View {
        let s = state.interview
        let interview = sitting.mode == .interview
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SitePageHead(eyebrow: sitting.mode == .mastermind ? "The mastermind" : "The interview", lead: interview ? "GlyphBot asks," : "You start,",   // (12-06) the conversation: it opens, he can take it anywhere
                             accent: interview ? "you talk." : "two minds make a third.",
                             lede: interview ? "Answer, or take it anywhere. Every word is saved."
                                 : "Bring what you are calling in. GlyphBot sharpens it, names what is in the way, and holds you to it. It sees your Gate.")
                VStack(alignment: .leading, spacing: 16) {
                    SiteSegment(titles: SittingModel.Mode.allCases.map(\.title), index: modeIndex, gold: true)
                    actions   // the act first: start or continue
                    if interview {
                        if let b = s?.bank, (b.total ?? 0) > 0 { bankCard(b) }
                        doors
                        startFrom
                        upNext
                        answered
                    }
                    SiteAction(title: "Settings", tone: .faint) { state.showSettings = true }
                }
                .padding(.horizontal, 20).padding(.bottom, 28)
            }
        }
        .background { SiteGround() }
        .task { await state.loadState(model: model) }
        .refreshable { await state.loadState(model: model) }
    }

    /// The questions, before he sits down: the topics the interviewer draws from (the newest five unused) and the bank questions it may reword.
    private var upNext: some View {
        let s = state.interview
        return GlyphCard(title: "Up next", note: "The interviewer sees these, newest first, and rewords them to fit where the talk is.", folds: true, peek: s?.queue?.first?.text ?? s?.bank_next?.first?.text) {
            if let q = s?.queue, !q.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(q.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { SiteRule() }
                        questionLine(t.text, tag: nil)
                    }
                }
            } else if s == nil {
                if let m = state.message {
                    Text(m).siteBody(14)
                    SiteAction(title: "Try again") { Task { await state.loadState(model: model) } }
                } else { SitePulse() }
            } else if s?.queue == nil {
                Text("The queue shows here once the server has its update.").siteBody(14)
            } else {
                Text("Nothing is queued. It will choose from the bank.").siteBody(14)
            }
            if let b = s?.bank_next, !b.isEmpty {
                SiteRule()
                Text("From the bank").siteLabel(11)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(b.enumerated()), id: \.element.id) { i, q in
                        if i > 0 { SiteRule() }
                        questionLine(q.text, tag: q.round?.capitalized)
                    }
                }
            }
        }
    }

    private func questionLine(_ text: String, tag: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let tag { Text(tag).siteLabel(11) }
            Text(text).font(SiteFont.display(18)).foregroundStyle(Bone.ink(scheme)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// What he already answered, read only; the whole record is the Record tab.
    @ViewBuilder private var answered: some View {
        if let recent = state.interview?.recent, !recent.isEmpty {
            GlyphCard(title: "Already answered", note: "Read only. Every answer is kept word for word.", folds: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(recent.prefix(3).enumerated()), id: \.element.id) { i, r in
                        if i > 0 { SiteRule() }
                        VStack(alignment: .leading, spacing: 4) {
                            if let q = r.question { Text(q).font(SiteFont.body(13, relativeTo: .footnote)).foregroundStyle(Bone.inkSoft(scheme)).lineLimit(2) }
                            Text(r.answer).font(SiteFont.body(14)).foregroundStyle(Bone.inkSoft(scheme)).lineSpacing(3).lineLimit(3)
                        }
                        .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                SiteAction(title: "All answers") { state.tab = .record }
            }
        }
    }

    private func bankCard(_ b: GlyphBot.StateReply.Bank) -> some View {
        GlyphCard(title: "The 501") {
          Button { Task { await sitting.begin(model: model, walk: true) } } label: {   // 12-06 his ask: the 501 gets its own door
           VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(b.asked ?? 0) of \(b.total ?? 0) bank questions asked").font(SiteFont.body(14)).monospacedDigit().foregroundStyle(Bone.ink(scheme))
                Spacer()
                Text(b.next_round.map { "Next: \($0.capitalized)" } ?? "All asked").font(SiteFont.body(13, relativeTo: .footnote)).foregroundStyle(Bone.inkSoft(scheme))
            }
            ProgressView(value: Double(b.asked ?? 0), total: Double(max(1, b.total ?? 1))).tint(Bone.gold)
            HStack {
                Text("Walk the 501 in order").font(SiteFont.body(15)).foregroundStyle(Bone.ink(scheme))
                Spacer()
                Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(Bone.inkSoft(scheme))
            }
            .frame(minHeight: 44)
           }
           .contentShape(Rectangle())
          }
          .buttonStyle(.plain).disabled(b.next_round == nil)
        }
        .accessibilityElement(children: .combine)
    }

    /// The page's doors: one tap sits you down on that domain, with how much it already holds.
    private var doors: some View {
        let cov = state.interview?.coverage ?? [:]
        return GlyphCard(title: "Doors") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(GlyphBot.domains.enumerated()), id: \.element) { i, d in
                    if i > 0 { SiteRule() }
                    Button { sitting.domain = d; Task { await sitting.begin(model: model) } } label: {
                        HStack {
                            Text(GlyphBot.domainTitle(d)).font(SiteFont.body(15)).foregroundStyle(Bone.ink(scheme))
                            Spacer()
                            Text((cov[d] ?? 0) == 0 ? "Untouched" : "\(cov[d] ?? 0) answer\((cov[d] ?? 0) == 1 ? "" : "s")").font(SiteFont.body(13, relativeTo: .footnote)).foregroundStyle(Bone.inkSoft(scheme))
                            Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(Bone.inkSoft(scheme))
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// A spoken answer: its words go as any answer does; once the server has them, his voice is kept next to them.
    private func answerByVoice(_ heard: String) {
        sitting.draft = heard
        let clip = talk.takeClip()
        Task {
            let before = sitting.answers
            await sitting.send(model: model)
            if let clip, let sid = sitting.sid, sitting.answers > before { await GlyphBot.uploadVoice(clip, session: sid, model: model) }
            else if let clip { try? FileManager.default.removeItem(at: clip) }
        }
    }

    /// Two more ways in (his picks 12-06): a bank question he chooses, or one of his own archive pieces as the question.
    private var startFrom: some View {
        GlyphCard(title: "Start from") {
            Button { showPick = true } label: {
                GlyphRow(title: "Pick a question from the 501") { Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(Bone.inkSoft(scheme)) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            SiteRule()
            Button { Task { await openOnPiece() } } label: {
                GlyphRow(title: "A piece from your archive") { Image(systemName: "photo").foregroundStyle(Bone.inkSoft(scheme)) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let pieceNote { Text(pieceNote).siteBody(13) }
        }
    }

    /// One piece from the archive's manifest, at random among those with a picture; the sitting asks the story behind it.
    private func openOnPiece() async {
        pieceNote = nil
        guard let http = model.http else { pieceNote = "Not connected."; return }
        do {
            let d = try await http.send(RequestPlan(origin: "gallery", path: "archive/manifest.json"), timeout: 60)
            guard let p = try JSONDecoder().decode(ArchiveRoom.M.self, from: d).pieces.filter({ ($0.url ?? $0.thumb) != nil }).randomElement() else { pieceNote = "The archive came back empty."; return }
            var meta = ["cr": p.cr]
            if let v = p.title { meta["title"] = v }; if let v = p.cat { meta["cat"] = v }; if let v = p.medium { meta["medium"] = v }; if let v = p.note, !v.isEmpty { meta["note"] = String(v.prefix(300)) }
            await sitting.begin(model: model, opener: GlyphBot.Opener(piece: meta), pieceImage: URL(string: p.thumb ?? p.url ?? ""), pieceTitle: [p.title, p.cr].compactMap { $0 }.joined(separator: " \u{00B7} "))
        } catch { pieceNote = "The archive did not load. \(plainSentence(error))" }
    }

    private var thisSitting: some View {
        GlyphCard(title: "This sitting") {
            GlyphRow(title: "Domain") {
                Picker("Domain", selection: $sitting.domain) {
                    Text("GlyphBot picks").tag("")
                    ForEach(GlyphBot.domains, id: \.self) { Text(GlyphBot.domainTitle($0)).tag($0) }
                }.labelsHidden().pickerStyle(.menu)
            }
            SiteRule()
            GlyphRow(title: "Pressure") {
                Picker("Pressure", selection: $sitting.settings.boldness) { Text("Light").tag("light"); Text("Gentle").tag("gentle"); Text("Probing").tag("probing") }.labelsHidden().pickerStyle(.menu)
            }
            SiteRule()
            GlyphRow(title: "Length") {
                Picker("Length", selection: $sitting.settings.targetMin) { Text("Open").tag(0); Text("10 minutes").tag(10); Text("20 minutes").tag(20); Text("30 minutes").tag(30) }.labelsHidden().pickerStyle(.menu)
            }
            SiteRule()
            GlyphRow(title: "Go deeper on rich answers") { Toggle("Go deeper on rich answers", isOn: $sitting.settings.deep).labelsHidden() }
        }
    }

    private var voiceCard: some View {
        GlyphCard(title: "Voice", note: "It speaks each question in an Apple voice on this iPhone and hears you with Apple's on-device speech. Hands free or push to talk, the pause, the speed and the model are in Voice and answers.") {
            if talk.supported {
                GlyphRow(title: "Talk to it") { Toggle("Talk to it", isOn: Binding(get: { talk.on }, set: { talk.setOn($0) })).labelsHidden() }
            } else {
                Text("Voice answers need Speech Recognition and the microphone. Allow them for PL DEV in Settings.").siteBody(14)
            }
            SiteRule()
            NavigationLink { InterviewSettingsView(sitting: sitting) } label: {
                GlyphRow(title: "Voice and answers") { Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(Bone.inkSoft(scheme)) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// A saved sitting can be continued only while it is recent; a new sitting is always one tap.
    private var actions: some View {
        VStack(spacing: 12) {
            if sitting.savedSitting {
                Button("Continue the last sitting") { sitting.resume() }.buttonStyle(SitePill(gold: true))
                if let at = sitting.savedAt {
                    Text("Left off " + at.formatted(.relative(presentation: .named))).font(SiteFont.body(12, relativeTo: .caption)).foregroundStyle(Bone.inkSoft(scheme))
                }
                Button("Start a new sitting") { Task { await sitting.begin(model: model) } }.buttonStyle(SiteGhost())
            } else {
                Button("Start a new sitting") { Task { await sitting.begin(model: model) } }.buttonStyle(SitePill(gold: true))
            }
        }
        .padding(.top, 4)
    }

    // MARK: the sitting itself

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if let u = sitting.pieceImage {   // the archive piece this sitting opened on (12-06)
                        VStack(alignment: .leading, spacing: 6) {
                            AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { Color.clear.frame(height: 200) }
                                .frame(maxWidth: .infinity, maxHeight: 300).clipShape(RoundedRectangle(cornerRadius: Bone.rowRadius, style: .continuous))
                            if let t = sitting.pieceTitle { Text(t).siteLabel(11) }
                        }
                        .accessibilityElement(children: .combine).accessibilityLabel("The piece: \(sitting.pieceTitle ?? "from your archive")")
                    }
                    if sitting.lines.isEmpty && !sitting.busy {
                        SiteEmpty(title: "You start", detail: "Say what is on your mind. Nothing is sent until you press send.")
                    }
                    ForEach(sitting.lines) { l in
                        if l.mine {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(l.text).font(SiteFont.body(17)).foregroundStyle(Bone.ink(scheme)).lineSpacing(5).textSelection(.enabled)
                                if let i = sitting.lines.firstIndex(where: { $0.id == l.id }), sitting.lines[(i + 1)...].contains(where: { !$0.mine }) {
                                    Label("Saved word for word", systemImage: "checkmark").font(SiteFont.body(11, relativeTo: .caption)).foregroundStyle(Bone.goldDim)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10).id(l.id)
                            .accessibilityElement(children: .combine).accessibilityLabel("You: \(l.text)")
                        }
                        else {
                            // the question is the point of the screen: the latest one is set large, in the site's display face
                            let newest = l.id == sitting.lines.last?.id
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(l.text).font(newest ? SiteFont.display(22) : SiteFont.body(16)).foregroundStyle(newest ? (scheme == .dark ? Bone.gold : Bone.goldDim) : Bone.inkSoft(scheme)).lineSpacing(newest ? 5 : 4).textSelection(.enabled)
                                    HStack(spacing: 10) {
                                        Label(GlyphBot.seatTitle(l.seat), systemImage: GlyphBot.seatSymbol(l.seat)).font(SiteFont.body(11, relativeTo: .caption)).foregroundStyle(Bone.inkSoft(scheme))
                                        if newest, sitting.mode == .interview {   // the subject tag opens the Doors and the 501 (12-06)
                                            Button { showDoors = true } label: {
                                                Text(l.domain.flatMap { GlyphBot.domains.contains($0) ? GlyphBot.domainTitle($0) : nil } ?? "Doors")
                                                    .font(SiteFont.body(11, relativeTo: .caption, weight: .medium)).foregroundStyle(Bone.gold)
                                                    .padding(.horizontal, 10).frame(minHeight: 28).overlay(Capsule().strokeBorder(Bone.goldDim))
                                            }
                                            .buttonStyle(.plain).frame(minHeight: 44).accessibilityHint("Opens the doors and the 501")
                                        }
                                    }
                                }
                                Spacer(minLength: 24)
                            }
                            .id(l.id)
                            .contextMenu {
                                Button("Hear it", systemImage: "speaker.wave.2") { Task { note = await voice.speak(l.text, model: model) } }
                                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = l.text }
                            }
                            if newest, !l.choices.isEmpty, !sitting.done, !sitting.busy {
                                // tap answers (12-08); his own words in the box below always work too
                                FlowRow(spacing: 8) {
                                    ForEach(l.choices, id: \.self) { c in
                                        Button { Task { await sitting.pick(c, model: model) } } label: {
                                            Text(c).font(SiteFont.body(15, relativeTo: .body)).foregroundStyle(Bone.gold)
                                                .padding(.horizontal, 14).frame(minHeight: 44).overlay(Capsule().strokeBorder(Bone.goldDim))
                                        }
                                        .buttonStyle(.plain).accessibilityHint("Answers with this choice")
                                    }
                                }
                                .padding(.bottom, 8)
                            }
                        }
                    }
                    if sitting.busy { PLThinkingOrb(size: 34).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12).id("typing") }   // GlyphBot thinking (11-13)
                    if let e = sitting.error { SiteNote(text: e) }
                    if let note { SiteNote(text: note) }
                    if sitting.done { Text("The sitting is over: \(sitting.answers) answer\(sitting.answers == 1 ? "" : "s"), kept word for word. Its last line names the thread worth returning to.").siteBody(13).padding(.top, 8) }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            // A new question shows from its first word (it is set large and can be taller than the room left by the keyboard);
            // his own answer still lands at the bottom (his 11-29 screenshot: the keyboard hid the question's start).
            .onChange(of: sitting.lines.count) { _, _ in
                guard let last = sitting.lines.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: last.mine ? .bottom : .top) }
            }
            .onChange(of: answering) { _, on in
                guard on, let q = sitting.lines.last(where: { !$0.mine }) else { return }
                Task { try? await Task.sleep(for: .milliseconds(350)); withAnimation { proxy.scrollTo(q.id, anchor: .top) } }   // after the keyboard settles
            }
        }
        .background { SiteGround() }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                if talk.on { Button("Open the voice screen") { talk.setOn(true) }.font(Font.pl(.footnote)).frame(minHeight: 44) } else {
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Your answer", text: $sitting.draft, axis: .vertical).lineLimit(1...3).siteField().focused($answering)   // grows to 3 lines, then scrolls inside, so the question keeps its room
                        Button { Task { await sitting.send(model: model) } } label: { Image(systemName: "arrow.up.circle.fill").font(Font.pl(.largeTitle)).foregroundStyle(Bone.gold).frame(minWidth: 44, minHeight: 44) }
                            .disabled(sitting.busy || sitting.draft.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityLabel("Send")
                        if talk.supported {
                            Button {
                                talk.setOn(true)
                                if let q = sitting.lines.last, !q.mine, !sitting.done { talk.speak(q.text) { heard in answerByVoice(heard) } }
                            } label: { Image(systemName: "mic.circle").font(Font.pl(.largeTitle)).foregroundStyle(Bone.gold).frame(minWidth: 44, minHeight: 44) }
                                .accessibilityLabel("Answer by voice")
                        }
                    }
                }
                SiteAction(title: sitting.done ? "Finish" : "End the sitting", tone: .faint) { talk.stopAll(); Task { await sitting.end() } }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(Bone.ground(scheme))
            .overlay(alignment: .top) { SiteRule() }
        }
    }
}

// MARK: - Record: what the interviews have kept

struct GlyphRecordTab: View {
    let model: AppModel
    @Bindable var state: GlyphBotModel
    private let store = GlyphBotStore.shared
    @State private var door: String?   // a Coverage door he tapped
    @State private var query = ""
    @State private var player: AVAudioPlayer?   // his voice on an answer (12-06)
    @State private var playing: Int?

    private func play(_ id: Int) async {
        if playing == id { player?.stop(); playing = nil; return }
        guard let d = try? await GlyphBot.voice(id, model: model), let p = try? AVAudioPlayer(data: d) else { return }
        try? PLAudio.speaking()   // his own voice is speech: the spoken-audio route
        player = p; playing = id; p.play()
    }

    /// Answers arrive newest first; the ones from one sitting are gathered and turned oldest first, so a follow-up sits under its question.
    static func sittings(_ r: [GlyphBot.StateReply.Recent]) -> [[GlyphBot.StateReply.Recent]] {
        var out: [[GlyphBot.StateReply.Recent]] = []
        for x in r {
            if let s = x.sitting, out.last?.first?.sitting == s { out[out.count - 1].insert(x, at: 0) } else { out.append([x]) }
        }
        return out
    }

    var body: some View {
        List { Group {
            if let m = state.message { Text(m).font(Font.pl(.footnote)).foregroundStyle(.secondary) }
            if let s = state.interview {
                let cov = s.coverage ?? [:]
                let all = max(cov.values.reduce(0, +), 1)
                Section {
                    PracticeKpis(items: [("bank questions asked", "\(s.bank?.asked ?? 0) of \(s.bank?.total ?? 0)"), ("answers on record", "\(cov.values.reduce(0, +))")])
                    Text("The bank is the 501 prepared questions. The other answers are follow-ups and what you opened yourself.").font(Font.pl(.caption)).foregroundStyle(.secondary)
                    if let r = s.bank?.next_round {
                        Button { state.tab = .sit; Task { await state.sitting.begin(model: model, walk: true) } } label: {
                            HStack { Text("Next in the bank"); Spacer(); Text(r.capitalized).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(Font.pl(.caption2).weight(.bold)).foregroundStyle(.secondary) }
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityHint("Opens that round in Sit")
                    }
                }
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(GlyphBot.domains, id: \.self) { d in
                            Button { door = door == d ? nil : d } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack { Text(GlyphBot.domainTitle(d)).lineLimit(1).minimumScaleFactor(0.8); Spacer(); Text("\(cov[d] ?? 0)").monospacedDigit().foregroundStyle(.secondary) }
                                    ProgressView(value: Double(cov[d] ?? 0), total: Double(all)).tint(Bone.gold)   // share of all answers: the largest door no longer reads as finished
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).foregroundStyle(door == d ? Bone.gold : Color.primary)
                            .accessibilityAddTraits(door == d ? .isSelected : [])
                        }
                    }
                    let other = cov.filter { !GlyphBot.domains.contains($0.key) }.values.reduce(0, +)
                    if other > 0 { HStack { Text("Other"); Spacer(); Text("\(other)").monospacedDigit().foregroundStyle(.secondary) } }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Coverage")
                        Text("Each bar is that door's share of all answers. Tap a door to show only its answers.").font(Font.pl(.caption)).textCase(nil)
                    }
                }
                if let recent = s.recent, !recent.isEmpty {
                    let shown = recent.filter { r in (door == nil || r.domain == door) && (query.isEmpty || r.answer.localizedCaseInsensitiveContains(query) || (r.question ?? "").localizedCaseInsensitiveContains(query)) }
                    Section(door.map { "Answers: " + GlyphBot.domainTitle($0) } ?? "Recent answers") {
                        if shown.isEmpty { Text("No answer matches.").foregroundStyle(.secondary) }
                        ForEach(Array(Self.sittings(shown).enumerated()), id: \.offset) { _, turns in   // one sitting, in the order it was said
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(turns) { r in
                                    VStack(alignment: .leading, spacing: 4) {
                                        if let q = r.question { Text(q).font(Font.pl(.callout)).foregroundStyle(.secondary) }
                                        Text(r.answer).plReading()
                                        HStack {
                                            if let d = r.domain { Text(GlyphBot.domainTitle(d)) }; Ago(text: r.at)
                                            Spacer()
                                            if (r.voice ?? 0) > 0 {
                                                Button { Task { await play(r.id) } } label: { Image(systemName: playing == r.id ? "stop.circle" : "play.circle") }
                                                    .buttonStyle(.borderless).foregroundStyle(Bone.gold).frame(minWidth: 44, minHeight: 44)
                                                    .accessibilityLabel(playing == r.id ? "Stop your voice" : "Play your voice")
                                            }
                                            Button("Go deeper") {   // Reflection's "go deeper", his pick 12-06: a sitting opens under this one answer
                                                state.tab = .sit
                                                Task { await state.sitting.begin(model: model, opener: GlyphBot.Opener(deeperQ: r.question, deeperA: r.answer)) }
                                            }
                                            .buttonStyle(.borderless).foregroundStyle(Bone.gold).frame(minHeight: 44)
                                        }
                                        .font(Font.pl(.caption2)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            } else if !GlyphBot.interviewReady(model) {
                SiteEmpty(title: "The record needs the interviewer key", detail: "Your config has no key named interview. Add it to the config file and load it again.")
            } else if !OfflineState.shared.online {
                SiteEmpty(title: "The record needs a connection the first time", detail: "Once it has loaded, it stays on this iPhone for offline use.")
            } else if state.message != nil {
                // the load failed and said why above: a loader here would spin forever (11-14 sweep shot 11)
                SiteAction(title: "Try again") { Task { await state.loadState(model: model) } }
            } else {
                SitePulse()
            }
            Section {
                LabeledContent("Oracle questions on this phone", value: "\(store.turns.count)")
                LabeledContent("Waiting to sync", value: "\(store.unsynced.count)")
                if store.unsynced.count > 0 { Button("Sync now") { Task { await store.flush(model: model); state.publish() } } }
            } header: { Text("The Oracle") } footer: { Text("Every question is kept the moment you ask it, offline too, and syncs when the connection returns.") }
        }.listRowBackground(PLRowGround()) }
        .glyphList()
        .searchable(text: $query, prompt: "Search the last \(state.interview?.recent?.count ?? 0) answers")
        .refreshable { await state.loadState(model: model) }
        .task { await state.loadState(model: model) }
    }
}

/// This month's interview spend against the cap, at the top of the Sit tab (pl-cron's R1 door, `usage`). Says so when it cannot read it.
struct GlyphUsageRow: View {
    let model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var text = "Reading this month's spend…"

    var body: some View {
        HStack {
            Text("This month").siteLabel(11)
            Spacer()
            Text(text).font(SiteFont.body(13, relativeTo: .footnote)).monospacedDigit().foregroundStyle(Bone.inkSoft(scheme))
        }
        .task {
            do {
                let u = try await GlyphBot.usage(model: model)
                text = "$" + String(format: "%.2f", u.spent_usd ?? 0) + " of $" + String(format: "%.0f", u.cap_usd ?? 0) + " · " + (u.tier ?? "full") + " · \(u.turns ?? 0) turns"
            } catch {
                text = "Could not read the spend"
            }
        }
    }
}

/// The unasked 501, searchable; a tap opens a sitting on that question (his pick 12-06, Remento's "pick the questions").
struct PickQuestionSheet: View {
    let model: AppModel
    let onPick: (GlyphBot.StateReply.BankQ) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var rows: [GlyphBot.StateReply.BankQ] = []
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                if let note { Text(note).foregroundStyle(.secondary) }
                ForEach(rows) { r in
                    Button { onPick(r); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.text)
                            if let round = r.round { Text(round.capitalized).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .glyphList()
            .searchable(text: $q, prompt: "Search the unasked questions")
            .task(id: q) {
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }   // typing: wait for the pause
                do { rows = try await GlyphBot.bank(q, model: model); note = rows.isEmpty ? "No unasked question matches." : nil }
                catch { note = "Not read. \(plainSentence(error))" }
            }
            .navigationTitle("Pick a question").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

/// The question comes to him (his pick 12-06, Remento's "a question arrives"): the next bank question at 4 PM on his off days only,
/// Thursday to Saturday (his shifts are Sunday to Wednesday nights). A tap opens Sit walking the bank. Silent when PL DEV's notices are off.
enum GlyphBotNotice {
    static let days = 5...7   // Thu, Fri, Sat (1 = Sunday)
    static func schedule(next: String?) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: days.map { "glyphbot.question.\($0)" })
        guard UserDefaults.standard.bool(forKey: "pldev.notify"), let next, !next.isEmpty else { return }
        for wd in days {
            let c = UNMutableNotificationContent()
            c.title = "A question for you"
            c.body = next
            c.sound = .default
            c.threadIdentifier = "glyphbot"
            c.userInfo = [NotificationHub.linkKey: DeepLink.section(id: "glyphbot", path: ["interview"], query: ["walk": "1"]).url.absoluteString]
            var parts = DateComponents(); parts.weekday = wd; parts.hour = 16; parts.minute = 0
            try? await center.add(UNNotificationRequest(identifier: "glyphbot.question.\(wd)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)))
        }
    }
}
