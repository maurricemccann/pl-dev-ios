import SwiftUI

/// The Ultron pass (his ask 12-20, "Do the pl dev side now give it its ultron update"), matching the PC app Psyclaupse:
/// his name in his own hand over the gold orb, the PC's system rings with the mode switches, what was said last, and the Town.
/// Every piece leads somewhere: the rings to Performance, a pill or a feed row to its room, the street to the Town.

/// The crown on Today: the living core in its real mood, his handwritten name, the one status line. A tap opens Vision mode.
struct JarvisCrown: View {
    let line: String
    let down: Bool
    let link: PsyLink
    var open: () -> Void

    var body: some View {
        SwiftUI.Button(action: open) { crown }.buttonStyle(.plain).accessibilityHint("Opens Vision mode")
    }

    private var crown: some View {
        HStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 1)) { t in PsyOrb(mood: down ? .down : link.mood(at: t.date), voice: link.voice, size: 72) }
            VStack(alignment: .leading, spacing: 2) {
                Text("Psyclaupse").plHand(30, relativeTo: .largeTitle).foregroundStyle(PLOS.reactor)
                Text(line).font(Font.pl(.caption, design: .monospaced)).foregroundStyle(down ? PLTone.bad : .secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The PC's vitals as rings (PL Call's `pcstats`, the PC's own last thermal reading), then the mode pills.
struct JarvisSystem: View {
    let model: AppModel
    let pcUp: Bool?
    var performance: () -> Void
    var go: (JarvisRoom) -> Void
    private struct Reading: Decodable { let cpu_pct: String; let free_ram_gb: String; let temp_c: String }
    private struct Reply: Decodable { let thermal: [Reading]?; var game_mode: Bool? }
    @State private var r: Reply?
    @State private var failed = false
    @State private var gameAsk = false
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HUDLabel("SYSTEM")
            SwiftUI.Button(action: performance) {   // a button, not a NavigationLink: in a List row a link takes the whole row, and two open twice
                let last = r?.thermal?.last
                HStack(spacing: 18) {
                    ring("CPU", last.flatMap { Double($0.cpu_pct) }, fill: { $0 / 100 }, unit: "%", bad: { $0 > 85 })
                    // free RAM: the ring is full at 4 GB free (his bar 12-09: 4 fine, 2 low, 1 pushing it)
                    ring("RAM FREE", last.flatMap { Double($0.free_ram_gb) }, fill: { $0 / 4 }, unit: "G", bad: { $0 < 2 })
                    ring("TEMP", last.flatMap { Double($0.temp_c) }, fill: { $0 / 100 }, unit: "°", bad: { $0 > 85 })
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Performance")
            if r == nil && (failed || pcUp == false) {
                Text("Read from the PC; the rings fill when it answers.").font(Font.pl(.caption)).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    pill("Talk", "waveform") { go(.ask) }
                    pill("Approvals", "checkmark.seal") { go(.approvals) }
                    pill("Board", "square.grid.2x2") { go(.board) }
                    let on = r?.game_mode == true
                    pill(busy ? "Switching" : on ? "Game Mode on" : "Game Mode", busy ? "hourglass" : "gamecontroller.fill", lit: on) {
                        if on { Task { await setGame(false) } } else { gameAsk = true }
                    }
                    .disabled(busy || r == nil)
                }
            }
            if let note { Text(note).font(Font.pl(.caption)).foregroundStyle(.secondary) }
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .hudFrame()
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(30)) } }
        .confirmationDialog("Turn on Game Mode?", isPresented: $gameAsk, titleVisibility: .visible) {
            SwiftUI.Button("Game Mode on") { Task { await setGame(true) } }
            SwiftUI.Button("Not now", role: .cancel) {}
        } message: {
            Text("Closes Chrome, Slack, VSCodium and Phone Link on the PC, and pauses the board. PL Call stays up. Turn it off here or with Game Mode Off on the desktop.")
        }
    }

    private func ring(_ label: String, _ v: Double?, fill: (Double) -> Double, unit: String, bad: (Double) -> Bool) -> some View {
        let warn = v.map(bad) ?? false
        return VStack(spacing: 4) {
            ZStack {
                Circle().stroke(PLOS.reactor.opacity(0.15), lineWidth: 5)
                Circle().trim(from: 0, to: min(1, max(0, v.map(fill) ?? 0)))
                    .stroke(warn ? PLTone.bad : PLOS.reactor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(v.map { "\(Int($0.rounded()))\(unit)" } ?? "–").font(Font.pl(.caption, design: .monospaced)).monospacedDigit()
            }
            .frame(width: 62, height: 62)
            Text(label).font(Font.pl(.caption2, design: .monospaced)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func pill(_ title: String, _ icon: String, lit: Bool = false, _ act: @escaping () -> Void) -> some View {
        SwiftUI.Button(action: act) {
            Label(title, systemImage: icon).font(Font.pl(.subheadline)).padding(.horizontal, 14).frame(minHeight: PLMetric.touch)
        }
        .buttonStyle(.plain)
        .glassEffect(lit ? .regular.tint(PLOS.reactor.opacity(0.3)).interactive() : .regular.interactive(), in: Capsule())
    }

    private func load() async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil else { failed = true; return }
        do {
            let d = try await http.send(RequestPlan(origin: "call", path: "pcstats"), extraHeaders: ["X-Call-Key": key], timeout: 25, cache: false)
            r = try JSONDecoder().decode(Reply.self, from: d); failed = false
        } catch { failed = true }
    }

    /// The same switch as Home's PC card (HomeDashboard.setGame): never retried, a second run would close apps again.
    private func setGame(_ on: Bool) async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty else { note = "This phone has no PL Call key. Add it in Settings, Keys."; return }
        struct Answer: Decodable { let ok: Bool?; let on: Bool?; let said: [String]?; let error: String? }
        busy = true; note = nil
        defer { busy = false }
        do {
            let d = try await http.send(RequestPlan(origin: "call", method: "POST", path: "gamemode", query: ["on": on ? "1" : "0"]),
                                        idempotent: false, extraHeaders: ["X-Call-Key": key], timeout: 160, cache: false)
            let a = try JSONDecoder().decode(Answer.self, from: d)
            note = a.ok == true ? a.said?.last : "The PC did not switch: \(a.said?.last ?? a.error ?? "no reason given")."
            if let o = a.on { r?.game_mode = o }
        } catch HTTPClient.Failure.http(504) {
            note = "The PC is waiting on an admin prompt. Tap Yes on the PC, or double-click Game Mode On there."
        } catch {
            note = "PL Call did not answer. The PC may be asleep or off Tailscale."
        }
        await load()
    }
}

/// What was said last on the board (its conversation log, newest first); a row opens Ask.
struct JarvisFeed: View {
    let model: AppModel
    var go: (JarvisRoom) -> Void
    @State private var turns: [JarvisModel.Turn]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HUDLabel("LATELY")
            if let turns, !turns.isEmpty {
                ForEach(Array(turns.prefix(3).enumerated()), id: \.offset) { _, t in
                    SwiftUI.Button { go(.ask) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            if let you = t.you, !you.isEmpty { Text(you).font(Font.pl(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                            Text(t.jarvis ?? "").font(Font.pl(.footnote)).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: PLMetric.touch, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Call")
                }
            } else if failed {
                Text("Read from the PC; it shows when the PC answers.").font(Font.pl(.caption)).foregroundStyle(.secondary)
            } else if turns != nil {
                SwiftUI.Button("Nothing asked yet. Talk to start.") { go(.ask) }.font(Font.pl(.caption))
            } else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            do { turns = Array((try await Jarvis.get("api/conversation", JarvisModel.ConvReply.self, model: model)).turns?.reversed() ?? []); failed = false }
            catch { failed = true }
        }
    }
}

/// The Town street (PL DEV's own painter, night in dark mode, day in light); a tap opens the Town.
struct JarvisTownStrip: View {
    let model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SwiftUI.Button {
            if let u = URL(string: "pldev://section/town"), let l = DeepLink(url: u) { model.open(l) }
        } label: {
            // the picture is an overlay so its own width never sizes the row: as the row's content, the street (816 pt wide at this height)
            // made Today's whole stack 816 pt wide and centred, so every card began off the left edge (his screenshot 12-21)
            Color.clear.frame(maxWidth: .infinity).frame(height: 84)
                .overlay { Image(uiImage: TownPainter.street(mode: scheme == .dark ? .night : .day)).resizable().interpolation(.none).scaledToFill() }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: PLRadius.row, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text("TOWN ›").font(Font.pl(.caption, design: .monospaced)).foregroundStyle(PLOS.reactor)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.55), in: Capsule()).padding(8)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open the Town")
    }
}
