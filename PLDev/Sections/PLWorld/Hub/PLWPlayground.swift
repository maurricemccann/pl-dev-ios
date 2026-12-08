import RealityKit
import UIKit
import simd

/// v1's playground (playground.js): toy yards of blocks in his curve tile, two stair towers, and a curve ride between their tops, over the Heart. No goal, no score.
@MainActor final class PLWPlayground {
    let root = Entity()
    private var blocks: [(e: Entity, home: SIMD3<Float>)] = []
    private var ride: [SIMD3<Float>] = [], cool: Float = 0, taught = false
    private static let steps = 20, rise: Float = 0.36                    // under the character's 0.4 m step

    func build(_ tints: PLWTintBook) async {
        for th in [Float(45), 315] { yard(PLWMath.world(34, th), tints) }
        let a = PLWMath.world(36, 105), b = PLWMath.world(36, 255)
        tower(a, tints); tower(b, tints)
        let up = SIMD3<Float>(0, Float(Self.steps) * Self.rise + 0.5, 0), high = SIMD3<Float>(0, 14, 0)
        ride = PLWD.spline([a + up, a * 0.5 + SIMD3<Float>(0, 11, 0), high, b * 0.5 + SIMD3<Float>(0, 11, 0), b + up], per: 12)
        root.addChild(ModelEntity(mesh: await PLWD.tube(ride.map { $0 - SIMD3<Float>(0, 0.16, 0) }, radius: { 0.1 + 0.12 * sin(Float.pi * $0) }, sides: 8), materials: [ThreeDModels.goldMaterial()]))
    }

    private func yard(_ c: SIMD3<Float>, _ tints: PLWTintBook) {
        let colors = [SIMD3<Float>(0.95, 0.95, 0.95), SIMD3<Float>(0.91, 0.78, 0.38), SIMD3<Float>(0.81, 0.85, 1)]
        func put(_ at: SIMD3<Float>, _ size: Float, _ k: Int) {
            let s = SIMD3<Float>(repeating: size), shape = ShapeResource.generateBox(size: s)
            let e = tints.make(MeshResource.generateBox(size: s), rgb: colors[k % 3], textured: true, rough: 0.8, name: "plw.toy")
            e.components.set(CollisionComponent(shapes: [shape]))
            var body = PhysicsBodyComponent(shapes: [shape], mass: size * size * size * 4, mode: .dynamic)
            body.linearDamping = 0.5; body.angularDamping = 0.8
            e.components.set(body); e.components.set(PhysicsMotionComponent())
            e.position = at; root.addChild(e); blocks.append((e, at))
        }
        for i in 0..<3 { for j in 0..<(3 - i) { put(c + SIMD3<Float>((Float(j) - Float(2 - i) / 2) * 1.04, 0.52 + Float(i) * 1.02, 0), 1, i + j) } }
        let loose: [(Float, Float, Float)] = [(2.6, 1.4, 0.7), (-2.4, 2, 0.9), (1, 3, 0.8), (-1.2, 3.6, 1.1)]
        for (k, l) in loose.enumerated() { put(c + SIMD3<Float>(l.0, l.2 / 2 + 0.02, l.1), l.2, k) }
    }

    private func tower(_ c: SIMD3<Float>, _ tints: PLWTintBook) {
        let top = Float(Self.steps) * Self.rise, dark = SIMD3<Float>(0.30, 0.27, 0.36)
        func slab(_ mesh: MeshResource, _ shape: ShapeResource, _ rgb: SIMD3<Float>, _ at: SIMD3<Float>, yaw: Float = 0) {
            let e = tints.make(mesh, rgb: rgb, textured: true, rough: 0.8, name: "plw.tower")
            e.position = at; e.orientation = PLWMath.rot(yaw); PLWSolid.make(e, shapes: [shape]); root.addChild(e)
        }
        slab(.generateCylinder(height: top, radius: 1.2), .generateBox(size: SIMD3<Float>(1.7, top, 1.7)), dark, c + SIMD3<Float>(0, top / 2, 0))
        let size = SIMD3<Float>(1.7, 0.3, 1.4)
        for i in 0..<Self.steps {
            let a = Float(i) * 0.45
            slab(.generateBox(size: size), .generateBox(size: size), i % 3 == 0 ? SIMD3<Float>(0.9, 0.72, 0.3) : dark, c + SIMD3<Float>(cos(a) * 2.4, 0.1 + Float(i) * Self.rise, sin(a) * 2.4), yaw: -a)
        }
        slab(.generateCylinder(height: 0.3, radius: 1.5), .generateBox(size: SIMD3<Float>(2.4, 0.3, 2.4)), SIMD3<Float>(0.9, 0.72, 0.3), c + SIMD3<Float>(0, top + 0.1, 0))
    }

    func step(_ p: SIMD3<Float>, act: Bool, dt: Float) -> [PLWCommand] {
        for b in blocks {                                                // he pushes what he walks into; a block that falls out comes home
            let at = b.e.position
            if at.y < -4 { b.e.position = b.home; b.e.components.set(PhysicsMotionComponent()); continue }
            let d = SIMD3<Float>(at.x - p.x, 0, at.z - p.z), far = simd_length(d)
            if far < 1.15, far > 0.01, abs(at.y - p.y - 0.6) < 1.1 {
                var m = b.e.components[PhysicsMotionComponent.self] ?? PhysicsMotionComponent()
                let push = d / far * 2.6
                m.linearVelocity = SIMD3<Float>(push.x, m.linearVelocity.y, push.z); b.e.components.set(m)
            }
        }
        cool = max(0, cool - dt)
        guard cool == 0, let first = ride.first, let last = ride.last else { return [] }
        let atFirst = simd_distance(p, first) < 2, atLast = simd_distance(p, last) < 2
        guard atFirst || atLast else { return [] }
        if act {
            cool = 9
            return [.rail(points: atFirst ? ride : ride.reversed(), speed: 11)]
        }
        if !taught { taught = true; return [.caption("Hold ACT to ride the curve.")] }
        return []
    }
}
