import SwiftUI

/// Jarvis's face (his pick 12-03, from the Iron Man HUD references he sent): an arc reactor. A dark core, a bright inner
/// ring, three banks of tick marks, and two dashed rings turning opposite ways. `level` (0...1) is the real state: the
/// voice's loudness while speaking, a breath while thinking, a pulse while listening. Reduce Motion stops the turning and
/// the swelling; the glow still says the state.
struct ArcReactor: View {
    var level: Double
    var phase: Double
    var size: CGFloat
    var reduceMotion = false

    var body: some View {
        Canvas { ctx, sz in
            let r = min(sz.width, sz.height) / 2
            var g = ctx
            g.translateBy(x: sz.width / 2, y: sz.height / 2)
            let tint = PLOS.reactor, spin = reduceMotion ? 0 : phase
            func ring(_ rad: CGFloat, _ w: CGFloat, _ o: Double, dash: [CGFloat] = [], rot: Double = 0) {
                var p = Path(); p.addArc(center: .zero, radius: rad, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
                var h = g; h.rotate(by: .radians(rot))
                h.stroke(p, with: .color(tint.opacity(o)), style: StrokeStyle(lineWidth: w, dash: dash))
            }
            ring(r * 0.95, max(1, r * 0.06), 0.18)                                                    // housing
            ring(r * 0.84, max(1, r * 0.03), 0.5 + 0.4 * level, dash: [r * 0.24, r * 0.07], rot: spin * 0.4)
            ring(r * 0.72, max(1, r * 0.02), 0.45, dash: [r * 0.05, r * 0.05], rot: -spin * 0.7)
            ring(r * 0.55, max(1.5, r * 0.1), 0.7 + 0.3 * level)                                        // the bright ring
            for i in 0..<36 where i % 12 < 5 {                                                          // three banks of ticks
                let a = Double(i) / 36 * 2 * .pi + .pi / 6
                var t = Path()
                t.move(to: CGPoint(x: cos(a) * r * 0.36, y: sin(a) * r * 0.36))
                t.addLine(to: CGPoint(x: cos(a) * r * 0.44, y: sin(a) * r * 0.44))
                g.stroke(t, with: .color(tint.opacity(0.8)), lineWidth: max(0.75, r * 0.02))
            }
            g.fill(Path(ellipseIn: CGRect(x: -r * 0.34, y: -r * 0.34, width: r * 0.68, height: r * 0.68)),
                   with: .radialGradient(Gradient(colors: [.black, tint.opacity(0.2 + 0.45 * level)]), center: .zero, startRadius: 0, endRadius: r * 0.34))
        }
        .frame(width: size, height: size)
        .shadow(color: PLOS.reactor.opacity(0.3 + 0.5 * level), radius: size * 0.1 * (0.5 + level))
        .scaleEffect(reduceMotion ? 1 : 1 + 0.06 * level)
        .accessibilityHidden(true)
    }
}

/// A thin circuit trace (the references' HUD lines): a run, a 45-degree step, a run, a node at each end.
struct CircuitTrace: View {
    var body: some View {
        Canvas { ctx, sz in
            let y = sz.height / 2, step = min(6, sz.height / 2 - 1), x1 = sz.width * 0.58
            var p = Path()
            p.move(to: CGPoint(x: 3, y: y - step)); p.addLine(to: CGPoint(x: x1, y: y - step))
            p.addLine(to: CGPoint(x: x1 + step * 2, y: y + step)); p.addLine(to: CGPoint(x: sz.width - 3, y: y + step))
            ctx.stroke(p, with: .color(PLOS.reactor.opacity(0.45)), lineWidth: 1)
            for c in [CGPoint(x: 3, y: y - step), CGPoint(x: sz.width - 3, y: y + step)] {
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(PLOS.reactor.opacity(0.7)), lineWidth: 1)
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}
