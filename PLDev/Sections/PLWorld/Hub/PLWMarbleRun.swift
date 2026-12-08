import RealityKit
import UIKit
import simd

/// v2's marble run, its own numbers (marblerun.js): a 12 m spiral of his curve, gold rails on an ink spine, a bowl at the foot. ACT beside it drops a marble;
/// one that reaches the bowl gives one of his lines. shortcut: marbles follow the rails by arithmetic, not physics; change only if they must hit each other.
@MainActor final class PLWMarbleRun {
    let root = Entity()
    private static let turns: Float = 3, top: Float = 12, low: Float = 0.9, size: Float = 0.24, gravity: Float = 9.8
    private var path: [SIMD3<Float>] = [], dist: [Float] = []
    private var marbles: [(e: ModelEntity, s: Float, v: Float, rest: Float)] = []
    private var count = 0

    func build() async {
        let n = 240
        for i in 0...n {
            let t = Float(i) / Float(n), a = t * Self.turns * 2 * .pi
            let wide = 3.2 + 2.2 * sin(Float.pi * t) + 0.25 * sin(t * 17), y = Self.top - (Self.top - Self.low - 0.4) * (t * 0.85 + 0.15 * t * t)
            path.append(SIMD3<Float>(cos(a) * wide, y, sin(a) * wide))
        }
        let end = path[n], bowl = SIMD3<Float>(7.4, 0.35, 1.2)
        for i in 1...30 { path.append(Self.hermite(end, SIMD3<Float>(0, -2, 6), bowl, SIMD3<Float>(6, 0, 0), Float(i) / 30)) }
        dist = [0]
        for i in 1..<path.count { dist.append(dist[i - 1] + simd_distance(path[i], path[i - 1])) }

        let gold = ThreeDModels.goldMaterial()
        let ink = SimpleMaterial(color: UIColor(red: 0.11, green: 0.10, blue: 0.14, alpha: 1), roughness: 0.5, isMetallic: false)
        func swell(_ lo: Float, _ hi: Float) -> (Float) -> Float { { lo + (hi - lo) * sin(Float.pi * min(1, $0)) } }   // thick through the middle, never a point
        let up = SIMD3<Float>(0, 1, 0)
        for side in [Float(-1), 1] {
            let rail = path.indices.map { i -> SIMD3<Float> in
                let d = path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)]
                return path[i] + simd_normalize(simd_cross(d, up)) * (side * Self.size * 0.78) - up * (Self.size * 0.35)
            }
            root.addChild(ModelEntity(mesh: await PLWD.tube(rail, radius: swell(0.09, 0.15), sides: 8), materials: [gold]))
        }
        root.addChild(ModelEntity(mesh: await PLWD.tube(path.map { $0 - up * (Self.size * 1.3) }, radius: swell(0.14, 0.26), sides: 8), materials: [ink]))
        for k in 0..<9 {
            let p = path[Int((Float(k) + 0.5) / 9 * Float(n))] - up * (Self.size * 1.3)
            let foot = SIMD3<Float>(p.x * 1.25, -0.3, p.z * 1.25)
            let leg = (0...16).map { Self.hermite(p, SIMD3<Float>(0, -3, 0), foot, SIMD3<Float>(foot.x * 0.3, -4, foot.z * 0.3), Float($0) / 16) }
            root.addChild(ModelEntity(mesh: await PLWD.tube(leg, radius: swell(0.12, 0.21), sides: 8), materials: k % 2 == 0 ? [gold] : [ink]))
        }
        let rim = (0...32).map { i -> SIMD3<Float> in let a = Float(i) / 32 * 2 * .pi; return bowl + SIMD3<Float>(cos(a) * 1.1, -0.15, sin(a) * 1.1) }
        root.addChild(ModelEntity(mesh: await PLWD.tube(rim, radius: { _ in 0.15 }, sides: 10), materials: [gold]))
        let body = Entity(); body.position.y = 6.5
        PLWSolid.make(body, shapes: [ShapeResource.generateCapsule(height: 13 + 12.5, radius: 6.25)])   // he walks round it, never through the rails
        root.addChild(body)
    }

    /// `at` in this run's own frame. Returns a line when a marble lands.
    func step(_ at: SIMD3<Float>, act: Bool, dt: Float, line: () -> String?) -> [PLWCommand] {
        var out: [PLWCommand] = []
        guard let full = dist.last else { return out }
        if act, hypot(at.x, at.z) < 11, marbles.count < 5 {
            let hex = PLWRing.pageHex[count % 11]; count += 1
            let e = ModelEntity(mesh: .generateSphere(radius: Self.size), materials: [SimpleMaterial(color: .world(hex), roughness: 0.1, isMetallic: false)])
            e.position = path[0]; root.addChild(e)
            marbles.append((e, 0, 0.6, 0))
        }
        for i in marbles.indices {
            var m = marbles[i]
            if m.s < full {
                let k = index(m.s), seg = path[k + 1] - path[k], drop = -seg.y / max(0.001, simd_length(seg))
                m.v = max(0.8, m.v + (Self.gravity * drop * 5 / 7 - m.v * 0.35) * dt)      // a rolling ball, with a little drag
                m.s = min(full, m.s + m.v * dt)
                let j = index(m.s), f = (m.s - dist[j]) / max(0.001, dist[j + 1] - dist[j])
                m.e.position = simd_mix(path[j], path[j + 1], SIMD3<Float>(repeating: f))
                if m.s >= full, let l = line() { out.append(.caption(l)) }
            } else { m.rest += dt }
            marbles[i] = m
        }
        marbles.removeAll { m in if m.rest > 6 { m.e.removeFromParent(); return true }; return false }
        return out
    }

    private func index(_ s: Float) -> Int {
        var lo = 0, hi = dist.count - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if dist[m] <= s { lo = m } else { hi = m } }
        return lo
    }
    private static func hermite(_ a: SIMD3<Float>, _ ta: SIMD3<Float>, _ b: SIMD3<Float>, _ tb: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        let t2 = t * t, t3 = t2 * t
        let p = a * (2 * t3 - 3 * t2 + 1) + ta * (t3 - 2 * t2 + t)
        return p + b * (3 * t2 - 2 * t3) + tb * (t3 - t2)
    }
}
