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
        if let area, area != a { say(String(format: "%@ left after %.0f s, moment %@", "\(area)", clock, wasDone ? "DONE" : "NOT done")) }
        area = a; clock = 0; held = 0; stuck = 0; wasDone = false; giveUp = nil
        say("\(a) entered")
    }

    /// Once every 20 s of real time, so a report with no frames in it says so.
    func beat(frames: Int, ready: Bool) {
        say("\(frames) frames so far, ready \(ready), app \(UIApplication.shared.applicationState == .active ? "active" : "not active")")
    }

    func fell(_ p: SIMD3<Float>) { say(String(format: "%@ FELL at %.1f %.1f %.1f", "\(area ?? .hub)", p.x, p.y, p.z)) }

    /// The yaw to walk (nil = stand still) and whether ACT is down.
    func play(_ p: SIMD3<Float>, toward aim: SIMD3<Float>, arrived: Bool, done: Bool, dt: Float) -> (Float?, Bool) {
        clock += dt; jump = false; jumpHeld = false; actEdge = false
        if done, !wasDone { wasDone = true; say(String(format: "%@ moment done at %.0f s", "\(area ?? .hub)", clock)) }
        guard area != .hub else { if report != "BOT END" { say("BOT END") }; return (nil, false) }
        if clock > 120 {
            say(String(format: "%@ STUCK at %.1f %.1f %.1f, aiming %.1f %.1f %.1f, moment %@", "\(area ?? .hub)", p.x, p.y, p.z, aim.x, aim.y, aim.z, done ? "done" : "not done"))
            giveUp = area?.next; clock = 0
            return (nil, false)
        }
        if arrived, !done { actEdge = held == 0; held += dt; stuck = 0; mark = p; return (nil, true) }
        held = 0
        stuck += dt
        if simd_distance(p, mark) > 1 { mark = p; stuck = 0 }
        if stuck > 1.2 { jump = stuck < 1.25 + dt; jumpHeld = true; if stuck > 2.2 { stuck = 0 } }
        let d = aim - p
        guard simd_length(SIMD2(d.x, d.z)) > 0.05 else { return (nil, false) }
        return (atan2(-d.x, -d.z), false)
    }
}
