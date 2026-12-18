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

    /// A picture tour on his phone, as the desktop's (his word 12-15: the test runs on his phone once it is plugged in). A file
    /// plw-shots/run.txt put in Documents from the computer, one link per line (p1/fuzzy, hub/pack, p1/bot). Each is opened, left
    /// to draw and pictured four times into plw-shots; the app's log goes to plw-trace.txt while it runs. A bot line waits for
    /// BOT END, 25 minutes at most. PL World must be on screen. DONE marks the end.
    private var tourWatch: Task<Void, Never>?
    func stopWatching() { tourWatch?.cancel(); tourWatch = nil }   // the loop would otherwise poll for the app's whole life
    func watchForTour() {
        guard tourWatch == nil else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], dir = docs.appendingPathComponent("plw-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tourWatch = Task {
            let ask = dir.appendingPathComponent("run.txt")
            while !Task.isCancelled {
                if let text = try? String(contentsOf: ask, encoding: .utf8) {
                    try? FileManager.default.removeItem(at: ask)
                    await tour(text.split(whereSeparator: \.isNewline).map(String.init), into: dir, docs: docs)
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func tour(_ links: [String], into dir: URL, docs: URL) async {
        for old in ["plw-trace.txt", "plw-bot.txt", "plw-shots/DONE"] { try? FileManager.default.removeItem(at: docs.appendingPathComponent(old)) }
        PLWLog.toFile = true
        for (i, link) in links.enumerated() {
            let path = link.split(separator: "/").map(String.init)
            guard !path.isEmpty else { continue }
            PLWLog.note("tour opens \(link)")
            apply(path)
            if path.contains("bot") {
                for _ in 0..<300 { try? await Task.sleep(for: .seconds(5)); if PLWBot.log.contains("BOT END") { break } }
            } else { try? await Task.sleep(for: .seconds(20)) }
            for k in 1...4 {
                let file = dir.appendingPathComponent(String(format: "%02d-plworld-%@-%d.png", i + 1, link.replacingOccurrences(of: "/", with: "-"), k))
                if let data = await PLWEyes.png() { try? data.write(to: file) } else { PLWLog.note("FAILED picture \(link): no 3D view to picture") }
                let heroLine = await PLWEyes.inspect("hero") ?? "no world"
                PLWLog.note("tour hero \(link) \(k): \(heroLine)")   // the checker fails a screen whose pose never changes
                try? await Task.sleep(for: .seconds(3))
            }
        }
        apply(["home"])
        PLWLog.note("tour done")
        PLWLog.toFile = false
        try? Data("done".utf8).write(to: dir.appendingPathComponent("DONE"))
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
