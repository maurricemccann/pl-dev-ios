import Foundation
import simd

/// The feel probe (S367): pldev://section/plworld/p1/feel. Plays a fixed script of inputs (walk, run, stop, hop, leap, double jump) from the page's
/// start port and writes what it measured to Documents/plw-feel.txt, so the controls, the camera gap and the jump can be read as numbers
/// and set beside the reference game's, instead of claimed by eye. Simulated time only (the sum of dt), so a slow runner changes nothing.
@MainActor final class PLWFeel {
    struct Out { var move = SIMD2<Float>.zero, jump = false, held = false, reset = false }
    private static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("plw-feel.txt")
    private(set) var report = ""
    private(set) var finished = false

    // each test: a name, its length in seconds, and the inputs over time (t since the test began, the speed now)
    private let tests = ["walk", "run", "stop", "hop", "leap", "double"]
    private var index = -1, t: Float = 0, started = false, resetSent = false, settle: Float = 0
    private var series: [(Float, Float)] = [], top: Float = 0, y0: Float = 0, apex: Float = 0, airFrom: Float?, air: Float?, gapRest: Float = 0, gapMax: Float = 0, stopAt: Float?

    private func say(_ s: String) {
        report = s
        let old = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: Self.file, atomically: true, encoding: .utf8)
        PLWLog.note("feel: " + s)
    }

    private func begin() {
        t = 0; top = 0; series = []; apex = 0; airFrom = nil; air = nil; gapMax = 0; stopAt = nil; started = false
    }

    /// `speed` is his ground speed (m/s), `y` the capsule centre height, `grounded` after the last move, `gap` camera to hero in metres.
    func step(dt: Float, speed: Float, y: Float, grounded: Bool, gap: Float) -> Out {
        var o = Out()
        if finished { return o }
        if index < 0 { index = 0; begin() }
        let name = tests[index]
        if !started {                                    // each test starts from the page's start port, standing: reset, settle 0.8 s, then record where
            if !resetSent { resetSent = true; settle = 0; o.reset = true; return o }
            settle += dt
            if settle < 0.8 { return o }
            started = true; resetSent = false; y0 = y; gapRest = gap; t = 0
        }
        t += dt; gapMax = max(gapMax, gap); top = max(top, speed)
        switch name {
        case "walk":
            o.move = [0, 0.78]; series.append((t, speed))
            if t >= 1.6 { done("walk: top \(f(top)) m/s, 90% of it after \(f(rise())) s, camera gap \(f(gapRest)) m at rest, \(f(gapMax)) m at most") }
        case "run":
            o.move = [0, 1]; series.append((t, speed))
            if t >= 1.8 { done("run: top \(f(top)) m/s, 90% of it after \(f(rise())) s, camera gap \(f(gapRest)) m at rest, \(f(gapMax)) m at most") }
        case "stop":
            if t < 1.4 { o.move = [0, 1] } else { if stopAt == nil, speed < 0.3 { stopAt = t - 1.4 } }
            if t >= 3.4 { done("stop: let go of a run at \(f(top)) m/s, under 0.3 m/s after \(f(stopAt ?? -1)) s") }
        case "hop", "leap", "double":
            if t > 0.5, airFrom == nil, air == nil { o.jump = true; o.held = name != "hop"; airFrom = t }
            if name == "double", let a = airFrom, air == nil, t - a > 0.3, t - a < 0.34 { o.jump = true; o.held = true }
            if name == "leap", let a = airFrom, t - a < 1.2 { o.held = true }
            if name == "double", let a = airFrom, t - a < 1.2 { o.held = true }
            if let a = airFrom { apex = max(apex, y - y0); if air == nil, t - a > 0.2, grounded { air = t - a } }
            if t >= 3.5 { done("\(name): air \(f(air ?? -1)) s, apex \(f(apex)) m over the ground") }
        default: break
        }
        return o
    }

    private func done(_ line: String) {
        say(line)
        index += 1
        if index >= tests.count { finished = true; say("FEEL END"); return }
        begin()
    }
    /// seconds until the speed first reached 90% of the top it reached in this test
    private func rise() -> Float { series.first { $0.1 >= 0.9 * top }?.0 ?? -1 }
    private func f(_ x: Float) -> String { String(format: "%.2f", x) }
}
