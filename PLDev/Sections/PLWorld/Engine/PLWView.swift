import SwiftUI
import RealityKit

/// The play screen: the engine's view, the touch layer, the line that says what to do, the pause menu and the chapter card. Leaving the app saves.
struct PLWView: View {
    let store: PLWSaveStore
    var quiet = false
    let leave: () -> Void
    @State private var runtime: PLWRuntime
    @Environment(\.scenePhase) private var phase

    init(store: PLWSaveStore, quiet: Bool = false, bot: Bool = false, feel: Bool = false, leave: @escaping () -> Void) {
        self.store = store; self.quiet = quiet; self.leave = leave
        PLWLog.trace("view init quiet=\(quiet) bot=\(bot) feel=\(feel)")
        _runtime = State(initialValue: PLWRuntime(store: store, quiet: quiet, bot: bot, feel: feel))
        if ProcessInfo.processInfo.arguments.contains("-simLink") { PLWTuning.shared.debug = true }   // screenshot runs show the counter so a blank frame says why
    }

    var body: some View {
        let rt = runtime
        ZStack {
            WorldView(engine: rt.engine, background: .world(PLWRing.pageHex[0])) { _ in await rt.start() }.ignoresSafeArea()
            if !quiet {
                PLWControls(input: rt.input, canThrow: rt.canThrow)
                VStack {
                    Spacer()
                    Text(rt.caption ?? " ").font(PLWBook.hand(32)).foregroundStyle(PLG.gold).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                        .shadow(color: .black.opacity(0.9), radius: 4, y: 2).padding(.horizontal, 24).padding(.bottom, 84)
                        .opacity(rt.caption == nil ? 0 : 1).animation(.easeInOut(duration: 0.5), value: rt.caption)
                }
                .allowsHitTesting(false).sensoryFeedback(PLHaptic.select, trigger: rt.caption)
            }
            PLWHud(runtime: rt, quiet: quiet)
            if !quiet, rt.kept != nil {     // a glyph kept: his glyph large in house gold and its name, for a moment, then it goes (the reference opens a card; ours must not stop the walk)
                VStack(spacing: 8) {
                    if let art = rt.kept.flatMap({ PLWBook.glyphArt($0) }) { Image(uiImage: art).resizable().scaledToFit().frame(height: 120) }   // his glyph, as it stood in the world
                    else { Circle().fill(.white).frame(width: 64, height: 64) }
                    Text("Seed pack").font(PLWBook.hand(38)).foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.9), radius: 8, y: 3).offset(y: -30).transition(.scale(scale: 0.7).combined(with: .opacity)).allowsHitTesting(false)
                .accessibilityElement(children: .combine)
            }
            if let n = rt.notice { VStack { Text(n).font(.caption2).padding(.horizontal, 10).padding(.vertical, 5).background(.thinMaterial, in: Capsule()).padding(.top, 110); Spacer() } }
            if let c = rt.card { Group { if rt.ending { PLWEnding { rt.skipEnding() } } else { PLWCard(area: c) } }.transition(.opacity) }
            if rt.paused { PLWPause(runtime: rt, leave: leave).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.4), value: rt.card)
        .animation(.spring(duration: 0.45), value: rt.kept)
        .animation(.easeOut(duration: 0.2), value: rt.paused)
        .background(Color.black)
        .onChange(of: phase) { _, p in if p != .active { store.flush(); if rt.ready, !quiet { rt.pause() } } }
        .onChange(of: rt.ready) { _, ready in if ready, PLWLaunch.shared.play?.pause == true { rt.pause() } }   // pldev://section/plworld/p1/hud/pause
        .onAppear { if !quiet { PLOrientation.allow(.landscape) } }   // the game is landscape, as the reference is; the title and pick stay upright
        .onDisappear { rt.stop(); if !quiet { PLOrientation.allow(.portrait) } }
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden()
    }
}

/// The top of the screen: pause, the page, the glyphs found and what to do now.
private struct PLWHud: View {
    let runtime: PLWRuntime
    let quiet: Bool
    @State private var showTitle = true      // the page's name shows for a few seconds on arrival, then leaves the screen to the world
    @State private var showHint = true       // each new line of help shows once, then fades; the world is the interface
    @State private var pack: PackKey?        // the seed pack being opened at the hub
    @State private var packNote = ""

    var body: some View {
        let _ = runtime.found
        let page = runtime.current
        let got = runtime.store.save.glyphs.filter { $0.page == page }.count
        VStack(spacing: 8) {
            if !quiet {
                HStack(alignment: .top, spacing: 12) {
                    Button { runtime.pause() } label: {
                        Image(systemName: "pause.fill").font(.system(size: 15, weight: .medium)).frame(width: 44, height: 44)
                            .background(.black.opacity(0.32), in: Circle()).foregroundStyle(.white.opacity(0.85))
                    }
                    .accessibilityLabel("Pause")
                    Spacer()
                    if page != .hub {                  // only the count, in his hand and house gold, no plate behind it
                        HStack(spacing: 14) {
                            if PLWLives.plays(page: page.page) {       // lives: one heart each, only in an area that plays with them
                                HStack(spacing: 4) { ForEach(0..<runtime.lives.left, id: \.self) { _ in Image(systemName: "heart.fill").font(.system(size: 17)) } }
                                    .foregroundStyle(PLG.gold).shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                                    .accessibilityElement(children: .ignore).accessibilityLabel("Lives left, \(runtime.lives.left)")
                            }
                            Text("\(got) of 3").font(PLWBook.hand(34)).foregroundStyle(PLG.gold)
                                .shadow(color: .black.opacity(0.85), radius: 4, y: 2).frame(minHeight: 44)
                                .accessibilityLabel("Seeds found on this page, \(got) of 3")
                        }
                    }
                    if let key = runtime.store.save.packKeys?.first {   // a pack opens wherever it was found (his ruling 12-17); with no signal it waits in the bag
                        let n = runtime.store.save.packKeys?.count ?? 0
                        Button {
                            packNote = ""; pack = PackKey(id: key)      // opens wherever it is, with or without signal (his ruling 12-17)
                        } label: {
                            Label(n == 1 ? "1 pack" : "\(n) packs", systemImage: "shippingbox.fill").font(PLWBook.hand(28)).foregroundStyle(PLG.gold)
                                .shadow(color: .black.opacity(0.85), radius: 4, y: 2).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(n == 1 ? "1 seed pack to open" : "\(n) seed packs to open")
                    }
                }
                if !packNote.isEmpty {
                    Text(packNote).font(.subheadline.weight(.medium)).foregroundStyle(.white).shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                }
                Text(page.title).font(PLWBook.hand(30)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.85), radius: 4, y: 2).opacity(showTitle ? 1 : 0).animation(.easeInOut(duration: 0.8), value: showTitle)
                    .allowsHitTesting(false)
                if !runtime.hint.isEmpty {
                    Text(runtime.hint).font(.subheadline.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1).padding(.horizontal, 14).padding(.vertical, 6)
                        .opacity(showHint ? 1 : 0).animation(.easeInOut(duration: 0.8), value: showHint).allowsHitTesting(false)
                }
            }
            if PLWTuning.shared.debug {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(runtime.fps) fps   \(String(format: "%.1f", runtime.frameMS)) ms   worst \(String(format: "%.0f", runtime.worstMS)) ms")
                    Text(runtime.readout).foregroundStyle(.white.opacity(0.7))
                    if !runtime.botReport.isEmpty { Text(runtime.botReport) }
                }
                .font(.system(.caption2, design: .monospaced)).foregroundStyle(.white).padding(8).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                .allowsHitTesting(false)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.top, 14)
        .task { await PLWPackSync.flush() }
        .task(id: page) { showTitle = true; try? await Task.sleep(for: .seconds(3.5)); showTitle = false }
        .task(id: runtime.hint) { showHint = true; try? await Task.sleep(for: .seconds(6)); showHint = false }
        .earnsPack($pack)
        .onChange(of: pack) { was, now in
            // The pack leaves the bag only once the server holds it (one pack per key for good, so asking again deals nothing new).
            guard now == nil, let key = was?.id else { return }
            Task {
                if PLWPackSync.pending.contains(key) {      // opened with no signal: it leaves the bag now and the Worker is asked once there is signal
                    runtime.store.commit { $0.packKeys?.removeAll { $0 == key }; $0.packs = $0.packKeys?.count }
                    packNote = "Opened. It is kept on the PL World shelf once you are online."; return
                }
                guard (try? await Packs.open(key, model: AppModel.shared)) != nil else { packNote = "That pack is still in your bag."; return }
                runtime.store.commit { $0.packKeys?.removeAll { $0 == key }; $0.packs = $0.packKeys?.count }
                packNote = "Kept on the PL World shelf in PL Binder."   // the save store is not observed: this change redraws the count
            }
        }
        .overlay {
            if runtime.loadFailed { Text("This place did not load. Pause and pick another.").font(.footnote).padding(12).background(.thinMaterial, in: Capsule()) }
        }
    }
}

/// The card between places. On a page it is his whole book page, full size, with nothing written over it (his ask 12-16: "remove the titles from the page so each
/// loading screen is a full version of the books page"); the hub and free play have no plate, so they keep their colour, number and name.
private struct PLWCard: View {
    let area: PLWArea
    var body: some View {
        ZStack {
            Color(uiColor: .world(area.hex)).ignoresSafeArea()
            if let p = area.page, let plate = PLWBook.plate(p) {
                Color.black.ignoresSafeArea()
                Image(uiImage: plate).resizable().scaledToFit().ignoresSafeArea().accessibilityLabel("\(area.chapter), \(area.title)")
                VStack { Spacer(); ProgressView().tint(.white).padding(.bottom, 28) }
            } else {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: 12) {
                    Text(area.chapter).font(.subheadline).tracking(2).opacity(0.85)
                    Text(area.title).font(.custom("MaurriceMccannPsychedHandw-Rg", size: 52))
                    ProgressView().tint(.white).padding(.top, 18)
                }
                .multilineTextAlignment(.center).foregroundStyle(.white).padding(32)
            }
        }
    }
}

/// Pause: go on, go anywhere, change how it feels, leave.
private struct PLWPause: View {
    let runtime: PLWRuntime
    let leave: () -> Void
    @Bindable private var tuning = PLWTuning.shared

    init(runtime: PLWRuntime, leave: @escaping () -> Void) { self.runtime = runtime; self.leave = leave }

    var body: some View {
        let save = runtime.store.save
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    Text("Paused").font(.system(size: 30, weight: .semibold, design: .serif)).foregroundStyle(PLG.gold)
                    Button { close() } label: { Text("Keep playing").font(.headline).frame(maxWidth: 260).padding(.vertical, 12) }
                        .buttonStyle(.borderedProminent).tint(PLG.gold).foregroundStyle(.black)
                    Text("\(save.completed.filter { $0.page != nil }.count) of 11 pages, \(save.glyphs.count) of 42 glyphs").font(.footnote).foregroundStyle(.white.opacity(0.7))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(PLWArea.allCases, id: \.rawValue) { a in place(a, save) }
                    }
                    PLWBookShelf(done: save.completed)
                    looks(save)
                    VStack(spacing: 10) {
                        slider("Walk", $tuning.walk, 3...10)
                        slider("Run", $tuning.run, 6...16)
                        slider("Look", $tuning.look, 0.3...3)
                        slider("Camera", $tuning.camDist, 2...8)
                        Toggle("Sound", isOn: $tuning.sound)
                        Toggle("First person", isOn: $tuning.firstPerson)
                        Toggle("Guide light", isOn: $tuning.guide)
                        Toggle("Frame counter", isOn: $tuning.debug)
                        Button("Reset feel") { tuning.reset() }.frame(minHeight: 44)
                    }
                    .font(.subheadline).tint(PLG.gold)
                    Button { tuning.persist(); leave() } label: { Text("Leave PL World").font(.headline).frame(maxWidth: 260).padding(.vertical, 12) }
                        .buttonStyle(.bordered).tint(.white)
                }
                .foregroundStyle(.white).padding(24).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
        }
        .accessibilityAction(.escape) { close() }
    }

    private func close() { tuning.persist(); runtime.resume() }

    /// The wardrobe: tap a look and he wears it.
    private func looks(_ save: PLWSave) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
            ForEach(PLWHeroLook.allCases, id: \.rawValue) { l in
                let on = runtime.look == l, open = l.open(save)
                Button { runtime.wear(l) } label: {
                    VStack(spacing: 4) {
                        Circle().fill(Color(uiColor: l.swatch)).frame(width: 34, height: 34).overlay(Circle().strokeBorder(on ? PLG.gold : .white.opacity(0.4), lineWidth: on ? 3 : 1))
                        Text(l.rawValue.capitalized).font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60).opacity(open ? 1 : 0.35)
                }
                .buttonStyle(.plain).disabled(!open).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func place(_ a: PLWArea, _ save: PLWSave) -> some View {
        let done = save.completed.contains(a), here = a == runtime.current
        return Button { tuning.persist(); runtime.travel(to: a) } label: {
            HStack(spacing: 8) {
                Circle().fill(Color(uiColor: .world(a.hex))).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(here ? "You are here" : done ? "Done" : a.chapter).font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                if done { Image(systemName: "checkmark").font(.caption).foregroundStyle(PLG.gold) }
            }
            .padding(10).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(here ? 0.16 : 0.07)))
        }
        .buttonStyle(.plain)
    }

    private func slider(_ name: String, _ v: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        HStack { Text(name).frame(width: 76, alignment: .leading); Slider(value: v, in: range).accessibilityLabel(name) }
    }
}

private extension PLWGlyph {
    /// His name for each glyph, as the card says it.
    var title: String {
        switch self {
        case .glyphGuy: "Glyph Guy"
        case .loveYourself: "Love Yourself"
        case .money: "Money"
        case .povertyToLuxury: "Poverty to Luxury"
        case .smiley: "Smiley"
        case .moneyGrin: "Money Grin"
        }
    }
}
