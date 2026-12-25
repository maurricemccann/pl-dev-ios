import Foundation
import simd
import UIKit

/// The player bot (S366): pldev://section/plworld/p1/bot. Walks each page's path, holds ACT at the goal, leaves by the tunnel, and writes one line per
/// page (done or stuck, where, how long) to Documents/plw-bot.txt, so a build can be proven playable with nobody holding the phone.
@MainActor final class PLWBot {
    private(set) var report = ""
    private(set) var jump = false, jumpHeld = false, actEdge = false
    private(set) var giveUp: PLWArea?
    private var area: PLWArea?, clock: Float = 0, held: Float = 0, stuck: Float = 0, mark = SIMD3<Float>.zero, wasDone = false
    private var walked: Float = 0, lastAt: SIMD3<Float>?, wasPit = false, lostLives = 0, rests: [String] = []
    /// The drill (spec S368 section 10, the one final playtest): the first three pits after the halfway rest are walked into on purpose, so one run shows a life
    /// lost, the return to the rest, and the area beginning again at zero. Every later pit is jumped.
    private var drill = 5   // page 1 keeps its falls until the lives run out and the page begins again; page 2 resets it to 3
    private var keptBefore: (seeds: Int, marks: Int)?, packLogged = false
    // the measures the area report prints (spec S368 section 10)
    private static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("plw-bot.txt")
    private var file: URL { Self.file }
    static var log: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

    private func say(_ line: String) {
        report = line
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + line + "\n").write(to: file, atomically: true, encoding: .utf8)
        PLWLog.note("bot: " + line)
    }

    func entered(_ a: PLWArea) {
        if let area, area != a { say(String(format: "%@ left after %.0f s, %.0f m walked, %ld lives lost, rests %@, moment %@", "\(area)", clock, walked, lostLives, rests.isEmpty ? "none" : rests.joined(separator: "+"), wasDone ? "DONE" : "NOT done")) }
        if a == .p2 { drill = 3 }   // page 2 gets its own drill (page 1 used the first three pits up)
        area = a; clock = 0; held = 0; stuck = 0; wasDone = false; giveUp = nil; walked = 0; lastAt = nil; wasPit = false; lostLives = 0; rests = []
        say("\(a) entered")
    }

    /// Once every 20 s of real time, so a report with no frames in it says so.
    func beat(frames: Int, ready: Bool) {
        say("\(frames) frames so far, ready \(ready), app \(UIApplication.shared.applicationState == .active ? "active" : "not active")")
    }

    /// A life lost in an area that plays with lives (not a FELL: the area took it on purpose). `left` 0 means the area begins again.
    func lifeLost(_ p: SIMD3<Float>, left: Int, rest: String) {
        lostLives += 1; if drill > 0 { drill -= 1 }
        say(String(format: "%@ life lost at %.1f %.1f %.1f after %.0f m, %ld left, back at rest %@", "\(area ?? .hub)", p.x, p.y, p.z, walked, left, rest))
    }

    /// A rest reached: where in the walk, so the halfway rest can be checked against the length of the route.
    func rested(_ port: String) {
        rests.append(port)
        say(String(format: "%@ rest %@ at %.0f m, %.0f s", "\(area ?? .hub)", port, walked, clock))
    }

    /// A thing the thrown dream (or a ride) hit.
    func struck(_ id: String) { say(String(format: "%@ struck %@ at %.0f s", "\(area ?? .hub)", id, clock)) }

    /// A seed taken: which one, how far and how long into the walk.
    func seed(_ slot: UInt8) { say(String(format: "%@ seed %ld taken at %.0f m, %.0f s", "\(area ?? .hub)", Int(slot), walked, clock)) }

    /// The last life is gone and the page begins again: the finds are counted here and again on re-entering, and must match.
    func restarted(seeds: Int, marks: Int) {
        drill = 0; keptBefore = (seeds, marks)
        say("\(area ?? .hub) RESTART at zero lives, finds before: \(seeds) seeds, \(marks) marks")
    }
    func verifyKept(seeds: Int, marks: Int) {
        guard let b = keptBefore else { return }
        keptBefore = nil
        say(b.seeds == seeds && b.marks == marks ? "\(area ?? .hub) RESTART KEPT EVERY FIND: \(seeds) seeds, \(marks) marks after" : "\(area ?? .hub) RESTART LOST FINDS: \(b.seeds) seeds, \(b.marks) marks before, \(seeds) and \(marks) after")
    }
    /// A won pack opened on the phone with no signal: the cards it dealt.
    func packOpenedOffline(_ key: String, cards: [String]) {
        guard !packLogged else { return }
        packLogged = true
        say("\(area ?? .hub) PACK OPENED OFFLINE \(key): \(cards.joined(separator: ", "))")
    }

    func fell(_ p: SIMD3<Float>) { say(String(format: "%@ FELL at %.1f %.1f %.1f", "\(area ?? .hub)", p.x, p.y, p.z)) }

    /// The yaw to walk (nil = stand still) and whether ACT is down.
    /// `pit`: no floor a stride ahead, so jump it.
    func play(_ p: SIMD3<Float>, toward aim: SIMD3<Float>, arrived: Bool, done: Bool, pit: Bool = false, dt: Float) -> (Float?, Bool) {
        clock += dt; jump = false; jumpHeld = false; actEdge = false
        if let q = lastAt { let step = simd_length(SIMD2(p.x - q.x, p.z - q.z)); if step < 3 { walked += step } }   // a put-back after a fall is not walking
        lastAt = p
        if done, !wasDone { wasDone = true; say(String(format: "%@ moment done at %.0f s, %.0f m walked", "\(area ?? .hub)", clock, walked)) }
        guard area != .hub else { if report != "BOT END" { say("BOT END") }; return (nil, false) }
        if clock > (area?.page != nil ? 900 : 120) {          // a page holds its whole walk, its games and the drill
            say(String(format: "%@ STUCK at %.1f %.1f %.1f, aiming %.1f %.1f %.1f, moment %@", "\(area ?? .hub)", p.x, p.y, p.z, aim.x, aim.y, aim.z, done ? "done" : "not done"))
            giveUp = area?.next; clock = 0
            return (nil, false)
        }
        if arrived, !done { let was = held; held += dt; actEdge = was == 0 || Int(was) != Int(held); stuck = 0; mark = p; return (nil, true) }   // a fresh press every second: a find that opens after a look (page 2's ledge) is taken when it does
        held = 0
        let jumpIt = pit && !(drill > 0 && rests.contains("half"))
        if jumpIt { jump = !wasPit; jumpHeld = true }
        wasPit = jumpIt
        stuck += dt
        if simd_distance(p, mark) > 1 { mark = p; stuck = 0 }
        if stuck > 1.2 { jump = stuck < 1.25 + dt; jumpHeld = true; if stuck > 2.2 { stuck = 0 } }
        let d = aim - p
        guard simd_length(SIMD2(d.x, d.z)) > 0.05 else { return (nil, false) }
        return (atan2(-d.x, -d.z), false)
    }
}
