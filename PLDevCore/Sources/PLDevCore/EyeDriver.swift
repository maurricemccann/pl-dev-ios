import Foundation

// The motion of Psyclaupse's eye on the phone: the PC app's rules (jarvis-os native/src/hud.rs, Orb::step, and eye_gpu.rs, EyeFrame::of),
// kept in step by one table of numbers that both sides test against. The eye eases toward the mood, looks about in short jumps like a real
// one, blinks every few seconds and opens its pupil while it listens. No screen and no GPU here, so CI can test it; the app's EyeView hands
// `floats` to the shader. Left out, because the phone has no signal for them: the PC's "a tool is running" and "the wake word fired" cues.

/// The eye's live values. `step` once a frame, then `floats` for the shader.
public struct EyeDriver: Sendable {
    /// How awake it is, 0...1.
    public private(set) var level: Float = 0.18
    /// The dust's slow turn, in radians.
    public private(set) var angle: Float = 0
    /// Thinking folds the dust, a finished reply flushes it, and `listen` is how loud the listening is: each 0...1.
    public private(set) var fold: Float = 0
    public private(set) var flush: Float = 0
    public private(set) var listen: Float = 0
    /// Where it looks: toward his right, and up, in radians.
    public private(set) var gaze = SIMD2<Float>(0, 0)
    /// How far the lids are shut (0...1), and the pupil's size (1 at rest).
    public private(set) var blink: Float = 0
    public private(set) var pupil: Float = 1
    /// The mood's colour over the house gold: 1, 1, 1 draws the eye as it was picked.
    public private(set) var tint = SIMD3<Float>(1, 1, 1)
    /// The shader's clock: the last `now`.
    public private(set) var t: Float = 0
    private var spin: Float = 0.35
    private var last: Double?
    private var aim = SIMD2<Float>(0, 0)
    private var nextLook = 0.0
    private var blinkAt: Double?

    public init() {}

    /// (level, spin, colour over gold) the live values ease toward. The colours are the PC's: gold c9a84c, amber c8923f, red e05545, grey 6e6e6e.
    static func target(_ mood: PsyMood) -> (level: Float, spin: Float, tint: SIMD3<Float>) {
        let gold = SIMD3<Float>(1, 1, 1)
        switch mood {
        case .idle: return (0.18, 0.35, gold)
        case .listen: return (0.45, 0.5, gold)
        case .think: return (0.4, 1.6, gold)
        case .ask: return (0.55, 0.6, SIMD3<Float>(200.0 / 201.0, 146.0 / 168.0, 63.0 / 76.0))
        case .speak: return (0.5, 0.8, gold)
        case .done: return (0.7, 0.6, gold)
        case .error: return (0.3, 0.2, SIMD3<Float>(224.0 / 201.0, 85.0 / 168.0, 69.0 / 76.0))
        case .down: return (0, 0, SIMD3<Float>(110.0 / 201.0, 110.0 / 168.0, 110.0 / 76.0))
        }
    }

    /// `now` is seconds since the eye first drew: a small number, because the shader's clock is a Float.
    /// `voice` (0...1) is how loud the speaking or the listening is.
    /// `still` (Reduce Motion, or not connected) goes straight to the mood's look: no blink, no glances, no kneading.
    public mutating func step(_ mood: PsyMood, at now: Double, voice: Double, still: Bool = false) {
        // a wild clock or level must never stop the app: both are brought into range first
        let now = now.isFinite ? min(max(0, now), 1e9) : 0
        let voice = Float(voice.isFinite ? min(1, max(0, voice)) : 0)
        let dt: Float = still ? 0 : Float(min(0.25, max(0, now - (last ?? now))))
        last = now
        func toward(_ seconds: Float) -> Float { still ? 1 : 1 - exp(-dt / seconds) }
        let k = toward(0.32)
        let goal = Self.target(mood)

        var breath: Float = 0
        if !still, mood == .think { breath = 0.12 * sin(Float(now) * 2.5) }
        if !still, mood == .listen { breath = 0.2 * abs(sin(Float(now) * 5)) }
        let loud: Float = mood == .speak ? 0.45 * voice : 0
        level += (min(1, max(0, goal.level + breath + loud)) - level) * k
        spin += (goal.spin - spin) * k
        angle = (angle + spin * dt).truncatingRemainder(dividingBy: 2 * Float.pi)
        tint += (goal.tint - tint) * k

        // the shapes settle slower than the level
        let foldGoal: Float = mood == .think ? 0.8 : 0
        let flushGoal: Float = mood == .done ? 0.9 : 0
        let listenGoal: Float = mood == .listen ? voice : 0
        fold += (foldGoal - fold) * toward(0.6)
        flush += (flushGoal - flush) * k
        listen += (listenGoal - listen) * k

        // it looks at him while it listens, asks or speaks, up and aside while it thinks, and idly about otherwise
        switch mood {
        case .listen, .ask, .speak, .done, .down:
            aim = SIMD2<Float>(0, 0)
            nextLook = now + 0.6
        case .think:
            let left = still || Int(now / 2.6) % 2 == 0
            aim = SIMD2<Float>(left ? -0.17 : 0.17, 0.2)
            nextLook = now + 0.6
        case .idle, .error:
            if still {
                aim = SIMD2<Float>(0, 0)
            } else if now >= nextLook {
                let n = Self.whole(now * 7)
                aim = SIMD2<Float>((Self.h(n, 1) - 0.5) * 0.62, (Self.h(n, 2) - 0.5) * 0.3)
                nextLook = now + 0.9 + 2.6 * Double(Self.h(n, 3))
            }
        }
        // a look lands in about a tenth of a second
        gaze += (aim - gaze) * toward(0.055)

        if still {
            blink = 0
        } else {
            let start = blinkAt ?? now + 2.5
            let since = Float(now - start)
            blink = Self.blinkShape(since)
            blinkAt = since > 0.29 ? now + 2.6 + 4.6 * Double(Self.h(Self.whole(now * 3), 9)) : start
        }

        var want: Float = 1
        if mood == .listen { want = 1.16 }
        if mood == .think { want = 1.06 }
        if mood == .speak { want = 0.94 - 0.12 * voice }
        pupil += (want - pupil) * toward(0.22)
        t = still ? 0 : Float(now)
    }

    /// The shader's twenty floats (the `Eye` block of Eye.metal, 80 bytes) in its order. Centre and radius are in pixels;
    /// `plate` is the tone of the lids: 1 on the dark page, 0 (black) on the light one.
    public func floats(centerX: Float, centerY: Float, radius: Float, plate: Float) -> [Float] {
        let amp: Float = 0.05 + 0.22 * level + 0.25 * listen
        let open: Float = 0.92 + 0.16 * level
        let linearOut: Float = 0
        let padding: Float = 0
        return [centerX, centerY, radius, t, amp, level, angle, fold, flush, blink, open, pupil, gaze.x, gaze.y, linearOut, plate, tint.x, tint.y, tint.z, padding]
    }

    /// A fixed scatter in 0..<1 from a whole number and a salt (the PC's `h`), so the glances and the gaps between blinks are the PC's.
    static func h(_ i: UInt32, _ k: UInt32) -> Float {
        var x = (i &* 0x9E37_79B9) ^ (k &* 0x85EB_CA6B)
        x ^= x >> 15
        x = x &* 0x2C1B_3C6D
        x ^= x >> 12
        return Float(x % 10_000) / 10_000
    }

    /// A time as a whole number, held at the ends of the range (the PC's `as u32`), so no clock can overflow it.
    static func whole(_ x: Double) -> UInt32 { x.isFinite ? UInt32(min(max(x, 0), 4_294_967_295)) : 0 }

    static func ease(_ u: Float) -> Float {
        let u = min(1, max(0, u))
        return u * u * (3 - 2 * u)
    }

    /// The lids over one blink, `d` seconds in: shut in 85 ms, held 35 ms, open again in 170 ms.
    static func blinkShape(_ d: Float) -> Float {
        if d < 0 { return 0 }
        if d < 0.085 { return ease(d / 0.085) }
        if d < 0.12 { return 1 }
        return 1 - ease((d - 0.12) / 0.17)
    }
}
