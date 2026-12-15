import Foundation

/// Deep links into PL World (for the screenshot run and for him): pldev://section/plworld/<arg>.
/// home or pick: the title with the hero pick. hub, p1 ... p11: play there at once as GlyphGuy, no title, no hints. A second word girl: as GlyphGirl.
/// A second word bot: the game plays itself from there and reports. A second word feel: the feel probe measures walk, run, stop and the jumps and writes plw-feel.txt. A second word hud: with the controls and the hints. A second word pack: one unopened seed pack in the bag, so the hub shows its pack mark. A second word that names a look (kintsugi, toon, fuzzy ...): he wears it. With no link the title shows. Read by `PLWHome`.
@MainActor @Observable final class PLWLaunch {
    static let shared = PLWLaunch()
    struct Play: Equatable { var area: PLWArea; var hero: PLWHero; var bot: Bool; var hud: Bool; var feel = false; var pause = false; var look: String?; var pack = false }
    private(set) var play: Play?
    private(set) var store: PLWSaveStore?       // the throwaway save for the current link
    private(set) var stamp = 0                // bumps on every link so a repeat of the same link restarts the scene

    func apply(_ path: [String]) {
        guard let first = path.first?.lowercased() else { return }
        let rest = path.dropFirst().map { $0.lowercased() }
        if first == "home" || first == "pick" { play = nil; store = nil; stamp += 1; return }
        let area: PLWArea? = first == "hub" ? .hub : first.hasPrefix("p") ? Int(first.dropFirst()).flatMap { PLWArea(rawValue: $0) }.flatMap { $0 == .hub ? nil : $0 } : nil
        guard let area else { return }          // unknown words are ignored
        play = Play(area: area, hero: rest.contains("girl") ? .glyphGirl : .glyphGuy, bot: rest.contains("bot"), hud: rest.contains("hud"), feel: rest.contains("feel"), pause: rest.contains("pause"), look: rest.first { PLWHeroLook(rawValue: $0) != nil }, pack: rest.contains("pack"))   // "pause" opens the pause menu once the room is ready, so a screens run can picture it
        stamp += 1
        store = makeStore(for: play!)
    }

    /// A throwaway save that starts at `area`'s "start" port, so a screenshot run never touches his progress.
    private func makeStore(for p: Play) -> PLWSaveStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plw-launch-\(stamp).json")
        try? FileManager.default.removeItem(at: url)
        let s = PLWSaveStore(url: url)
        s.commit { $0.hero = p.hero; $0.look = p.look; if p.pack { $0.packs = 1; $0.packKeys = ["plw-p1-0"] }; $0.checkpointArea = p.area; $0.checkpointPort = "start"; $0.reached.insert(p.area) }
        return s
    }
}
