import SwiftUI

// Psyclaupse's living core on the phone. It is the PC app's eye, drawn by the PC's own shader (EyeView.swift, Eye.metal). If that program
// cannot be set up, the older gold cloud of grains stands in (jarvis-os native/src/hud.rs, particle_orb), drawn here by SwiftUI's Canvas.
// The cloud's shape says the state: it kneads at rest, folds into a turning sail while thinking, loosens on an error, and flushes when a reply is done.

/// The live values, eased toward the mood so nothing snaps. A plain class: stepping it must not redraw the screen by itself.
final class PsyOrbState {
    struct Frame { var level = 0.18, angle = 0.0, fold = 0.0, scatter = 0.0, flush = 0.0, t = 0.0; var rgb = SIMD3<Double>(0.90, 0.72, 0.31) }
    private var f = Frame()
    private var last: Double?
    private var spin = 0.35

    /// `voice` (0...1) is how loud the speaking or the listening is. `still` (Reduce Motion) goes straight to the mood's look.
    func step(_ mood: PsyMood, at t: Double, voice: Double, still: Bool) -> Frame {
        let dt = last.map { min(0.25, max(0, t - $0)) } ?? 0
        last = t
        let gold = SIMD3(0.90, 0.72, 0.31), amber = SIMD3(1.0, 0.62, 0.16), red = SIMD3(0.86, 0.30, 0.24), grey = SIMD3(0.43, 0.43, 0.43)
        let goal: (level: Double, spin: Double, rgb: SIMD3<Double>) = switch mood {
        case .idle: (0.18, 0.35, gold)
        case .listen: (0.35 + 0.4 * voice, 0.5, gold)
        case .think: (0.4 + (still ? 0 : 0.12 * sin(t * 2.5)), 1.6, gold)
        case .ask: (0.55, 0.6, amber)
        case .speak: (0.45 + 0.45 * voice, 0.8, gold)
        case .done: (0.7, 0.6, gold)
        case .error: (0.3, 0.2, red)
        case .down: (0, 0, grey)
        }
        let k = still ? 1 : 1 - exp(-dt / 0.32), slow = still ? 1 : 1 - exp(-dt / 0.6)
        f.level += (goal.level - f.level) * k
        spin += (goal.spin - spin) * k
        if !still { f.angle += spin * dt }
        f.rgb += (goal.rgb - f.rgb) * k
        f.fold += ((mood == .think ? 0.8 : 0) - f.fold) * slow
        f.scatter += ((mood == .error ? 1 : 0) - f.scatter) * slow
        f.flush += ((mood == .done ? 0.9 : 0) - f.flush) * k
        f.t = still ? 0 : t.truncatingRemainder(dividingBy: 3600)
        return f
    }
}

struct PsyOrb: View {
    let mood: PsyMood
    var voice: Double = 0
    let size: CGFloat
    @State private var state = PsyOrbState()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // small in the crown: fewer grains and frames, the same shape
        let big = size > 120
        Group {
            if let pipeline = EyeGPU.pipeline {
                // the eye takes no touches itself: the button around it does, through the shape below
                EyeView(mood: mood, voice: voice, still: still || mood == .down, light: scheme == .light, fps: big ? 60 : 30, pipeline: pipeline)
                    .allowsHitTesting(false)
            } else {
                TimelineView(.animation(minimumInterval: big ? 1.0 / 30 : 1.0 / 20, paused: still || mood == .down)) { tl in
                    let f = state.step(mood, at: tl.date.timeIntervalSinceReferenceDate, voice: voice, still: still || mood == .down)
                    Canvas { ctx, sz in PsyOrb.draw(&ctx, sz, f, grains: big ? 1300 : 260, light: scheme == .light) }
                }
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }

    private static func draw(_ ctx: inout GraphicsContext, _ sz: CGSize, _ f: PsyOrbState.Frame, grains: Int, light: Bool) {
        let c = CGPoint(x: sz.width / 2, y: sz.height / 2), r = min(sz.width, sz.height) * 0.33, t = f.t
        let tint = f.rgb * (light ? 0.72 : 1)   // darker on white, so the grains stay visible
        func color(_ v: SIMD3<Double>, _ o: Double) -> Color { Color(red: min(1, v.x), green: min(1, v.y), blue: min(1, v.z)).opacity(min(1, max(0, o))) }
        let lit = tint + (SIMD3(1.0, 0.72, 0.30) - tint) * f.flush

        let halo = r * 1.45
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - halo, y: c.y - halo, width: halo * 2, height: halo * 2)),
                 with: .radialGradient(Gradient(colors: [color(lit, 0.34 + 0.35 * f.level), .clear]), center: c, startRadius: 0, endRadius: halo))

        // the grains, sorted into six depths and drawn as six paths, far first: one fill each instead of thousands
        var layers = [Path](repeating: Path(), count: 6)
        let amp = 0.05 + 0.24 * f.level, golden = Double.pi * (3 - 5.0.squareRoot())
        let (sa, ca) = (sin(f.angle), cos(f.angle)), (st, ct) = (sin(0.35), cos(0.35)), (ax, az) = (cos(t * 0.21), sin(t * 0.21))
        for i in 0..<grains {
            let y0 = 1 - 2 * (Double(i) + 0.5) / Double(grains), rr = (1 - y0 * y0).squareRoot(), th = golden * Double(i)
            let h = (sin(Double(i) * 12.9898) * 43758.5453).magnitude.truncatingRemainder(dividingBy: 1)   // the same scatter every frame
            let shell = 0.76 + 0.24 * h.squareRoot()
            var x = rr * cos(th) * shell, y = y0 * shell, z = rr * sin(th) * shell
            let wave = sin(3.1 * x + 1.3 * t) * sin(2.7 * y - 0.9 * t) + 0.5 * sin(4.3 * z + 1.7 * t + 2 * y)
            let d = 1 + amp * wave
            x *= d; y *= d; z *= d
            if f.fold > 0.01 {   // flatten across the turning axis, then twist
                let across = (x * ax + z * az) * 0.55 * f.fold
                x -= across * ax; z -= across * az
                let a = f.fold * (2.4 * y + 1.1 * sin(t * 0.7 + 1.8 * x)), (sn, cs) = (sin(a), cos(a))
                (x, z) = (x * cs + z * sn, -x * sn + z * cs)
            }
            if f.scatter > 0.01 { let s = 1 + f.scatter * (0.2 + 0.5 * h); x *= s; y *= s; z *= s }
            let x2 = x * ca + z * sa, z2 = -x * sa + z * ca, y2 = y * ct - z2 * st, z3 = y * st + z2 * ct
            let near = min(1, max(0, (z3 + 1.2) / 2.4)), dot = (r / 150) * (0.8 + 1.7 * near) + 0.3
            layers[min(5, Int(near * 6))].addEllipse(in: CGRect(x: c.x + x2 * r - dot / 2, y: c.y + y2 * r - dot / 2, width: dot, height: dot))
        }
        let pale = SIMD3(0.96, 0.89, 0.76)
        for (i, p) in layers.enumerated() {
            let near = Double(i) / 5
            ctx.fill(p, with: .color(color(light ? lit : lit + (pale - lit) * near * 0.55, 0.22 + 0.7 * near + 0.2 * f.level)))
        }
        let heart = r * 0.32 * (1 + f.level)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - heart, y: c.y - heart, width: heart * 2, height: heart * 2)),
                 with: .radialGradient(Gradient(colors: [color(lit, 0.5 + 0.4 * f.level), .clear]), center: c, startRadius: 0, endRadius: heart))
    }
}
