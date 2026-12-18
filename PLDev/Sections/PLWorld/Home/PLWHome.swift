import SwiftUI
import UIKit

/// The title and the hero pick. He chooses who walks (GlyphGuy or GlyphGirl, same rig and clips); the choice is saved with the progress.
/// Continue picks up at the last checkpoint. Start over asks first.
struct PLWHome: View {
    @State private var store: PLWSaveStore?
    @State private var hero: PLWHero = .glyphGuy
    @State private var playing = false
    @State private var confirmReset = false

    var body: some View {
        let launch = PLWLaunch.shared
        PLWLog.trace("home body play=\(launch.play != nil) store=\(store != nil) playing=\(playing)")
        return Group {
            if let play = launch.play, let ls = launch.store {
                PLWView(store: ls, quiet: !play.hud, bot: play.bot, feel: play.feel) { launch.apply(["home"]) }.id(launch.stamp)
            } else if let store, playing {
                PLWView(store: store) { playing = false }
            } else if let store {
                title(store)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onDisappear { launch.stopWatching() }
        .task { launch.watchForTour(); PLWLog.trace("home task"); if store == nil { let s = PLWSaveStore(); hero = s.save.hero; store = s }; PLWLog.trace("home task done") }
    }

    private func title(_ store: PLWSaveStore) -> some View {
        VStack(spacing: 26) {
            Spacer()
            Text("PL World").font(.custom("MaurriceMccannPsychedHandw-Rg", size: 52)).foregroundStyle(PLG.gold)
            Text("Choose who walks.").font(.callout).foregroundStyle(.white.opacity(0.65))
            HStack(spacing: 18) {
                card(.glyphGuy, "GlyphGuy")
                card(.glyphGirl, "GlyphGirl")
            }
            Button {
                store.commit { $0.hero = hero }
                playing = true
            } label: {
                Text(store.existed ? "Continue" : "Begin").font(.headline).frame(maxWidth: 220).padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent).tint(PLG.gold).foregroundStyle(.black)
            .disabled(!PLWHeroFigure.available(hero))
            if store.existed {
                Button("Start over") { confirmReset = true }.font(.footnote).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .confirmationDialog("Start over?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { store.reset(hero: hero) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your pages and glyphs in PL World are cleared.") }
    }

    private func card(_ h: PLWHero, _ name: String) -> some View {
        let here = PLWHeroFigure.available(h), on = hero == h
        return Button { if here { hero = h } } label: {
            VStack(spacing: 8) {
                Group {
                    if here { PLWHeroPreview(hero: h) } else { Color.clear }   // the real gold hero, not the Town sprite sheet
                }
                .frame(width: 120, height: 150)
                Text(name).font(.subheadline.weight(.medium))
                if !here { Text("Coming").font(.caption2).foregroundStyle(.white.opacity(0.5)) }
            }
            .padding(12).foregroundStyle(.white.opacity(here ? 1 : 0.45))
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(on ? 0.12 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(on ? PLG.gold : .white.opacity(0.15), lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain).disabled(!here)
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

}

/// A small live view of the hero in house gold, standing idle, for the pick card (the same engine the game uses).
private struct PLWHeroPreview: View {
    let hero: PLWHero
    @State private var engine = WorldEngine(fov: 30)
    var body: some View {
        WorldView(engine: engine, background: .black) { e in
            let fig = PLWHeroFigure()
            await fig.load(hero, height: 1.7, clips: [(.idle, "idle")])
            fig.root.position = [0, -0.85, 0]; e.add(fig.root)
            PLWLog.note("home tile \(hero): \(fig.describe())")   // both tiles drew black in the simulator (run 49219459049); this says whether he loaded
            e.add(WorldLight.directional(3000, from: [1, 2, 3]))
            e.camera.position = [0, 0, 4.2]
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .allowsHitTesting(false)   // the card is the button; the 3D view must not eat the tap
        .accessibilityHidden(true)
    }
}
