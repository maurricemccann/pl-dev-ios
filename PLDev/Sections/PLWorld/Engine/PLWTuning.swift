import Foundation

/// The numbers that decide how he moves. One place, adjustable live from the debug panel and kept on the device,
/// so his "too slow, laggy" feedback is measured and tuned, never guessed. Defaults: walk 6 and run 10.5 m/s (his ruling), jump peak 1.77 m.
@MainActor @Observable final class PLWTuning {
    static let shared = PLWTuning()
    private let d = UserDefaults.standard

    var walk: Float
    var run: Float
    var look: Float                             // look sensitivity, a multiplier on the touch and pad turn rate (1 = the old 0.0035 rad per point)
    var camDist: Float                          // camera distance behind him, metres
    var debug: Bool
    var sound: Bool
    var firstPerson: Bool                       // his "Toggle both"
    var guide: Bool                             // the light that shows the way

    let gravity: Float = 18
    let jumpPeak: Float = 1.77, doubleJumpPeak: Float = 0.95
    let airControl: Float = 0.8                 // share of ground speed available in the air
    let groundAccel: Float = 45, airAccel: Float = 14
    let capsuleRadius: Float = 0.32, capsuleHeight: Float = 1.7
    let stepLimit: Float = 0.4, slopeLimitDegrees: Float = 50
    let orbSpeedFactor: Float = 3               // JUMP twice then ACT: he rolls as the dream orb at three times the speed

    private init() {
        walk = d.object(forKey: "plw.walk") as? Float ?? 6
        run = d.object(forKey: "plw.run") as? Float ?? 10.5
        look = d.object(forKey: "plw.look") as? Float ?? 1
        camDist = d.object(forKey: "plw.camDist3") as? Float ?? 3.2
        debug = d.bool(forKey: "plw.debug")
        firstPerson = d.bool(forKey: "plw.firstPerson")
        sound = d.object(forKey: "plw.sound") as? Bool ?? true
        guide = d.object(forKey: "plw.guide") as? Bool ?? true
    }

    func reset() { walk = 6; run = 10.5; look = 1; camDist = 3.2; persist() }
    /// Every live value on one line, ready to bake into the defaults above (spec 1.13).
    var line: String { String(format: "walk %.1f run %.1f look %.2f cam %.1f", walk, run, look, camDist) }
    /// Called by the debug panel after a change (the macro that makes this observable does not keep property observers).
    func persist() { d.set(walk, forKey: "plw.walk"); d.set(run, forKey: "plw.run"); d.set(look, forKey: "plw.look"); d.set(camDist, forKey: "plw.camDist3"); d.set(debug, forKey: "plw.debug"); d.set(guide, forKey: "plw.guide"); d.set(sound, forKey: "plw.sound"); d.set(firstPerson, forKey: "plw.firstPerson") }
}
