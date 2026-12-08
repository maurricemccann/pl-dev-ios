import RealityKit
import UIKit
import simd

// The tunnels between places (S366). One area is loaded at a time, so a passage is a dead-end tube at a way out: colour washes from this page to the
// next, his curve tile on the walls, first person inside, and partway in the runtime carries him to the place it leads to.

@MainActor final class PLWPassage {
    let to: PLWArea, port: String, length: Float
    let root = Entity()
    static let width: Float = 5, wall: Float = 2          // 4.5 m clear, the rooms' own mouth size
    private static let slices = 6

    /// `at`: the mouth, its local -Z pointing out of the room.
    init(to: PLWArea, port: String, at t: Transform, length: Float) {
        self.to = to; self.port = port; self.length = length
        root.name = "plw.passage.\(to)"
        root.transform = t; root.position.y += 0.02       // a hair above the room's own floor, so the two never blink
    }

    /// Metres past the mouth, or nil when he is not inside.
    func depth(_ world: SIMD3<Float>) -> Float? {
        let p = root.convert(position: world, from: nil)
        guard abs(p.x) < Self.width / 2 + 0.3, p.y > -1.5, p.y < 7, p.z <= 0, p.z >= -length - 1 else { return nil }
        return -p.z
    }

    func build(from a: UInt32, to b: UInt32, tints: PLWTintBook) {
        let ls = length / Float(Self.slices), ca = PLWMath.rgb(a), cb = PLWMath.rgb(b)
        func wash(_ t: Float) -> SIMD3<Float> { simd_mix(ca, cb, SIMD3<Float>(repeating: PLWMath.wash(t))) }
        if let slice = Self.sliceMesh(length: ls) {
            for k in 0..<Self.slices {
                let e = tints.make(slice, rgb: wash((Float(k) + 0.5) / Float(Self.slices)), textured: true, rough: 0.85, glow: 0.3, fixed: true, name: "passage.\(k)")
                e.position.z = -(Float(k) + 0.5) * ls
                root.addChild(e)
            }
        }
        let h = Self.width / 2, top = Self.wall + h
        // the end: the next page's colour, glowing
        let end = ModelEntity(mesh: .generatePlane(width: Self.width, height: top), materials: [UnlitMaterial(color: PLWMath.ui(cb))])
        end.position = SIMD3<Float>(0, top / 2, -length + 0.05); root.addChild(end)
        // the collar round the mouth hides the tube's outside and closes any gap to a wider room opening
        let collar: [(SIMD3<Float>, SIMD3<Float>)] = [(SIMD3(6, 9, 0.3), SIMD3(h + 3, 4, -0.5)), (SIMD3(6, 9, 0.3), SIMD3(-h - 3, 4, -0.5)), (SIMD3(Self.width, 4, 0.3), SIMD3(0, top + 2, -0.5))]
        for (size, at) in collar {
            let e = tints.make(MeshResource.generateBox(size: size), rgb: cb, textured: true, rough: 0.9, glow: 0.12, fixed: true, name: "passage.collar")
            e.position = at; PLWSolid.make(e, shapes: [ShapeResource.generateBox(size: size)]); root.addChild(e)
        }
        let body = Entity(); body.name = "passage.body"; body.position.z = -length / 2
        PLWSolid.make(body, shapes: Self.shapes(length: length)); root.addChild(body)
        let lamp = Entity(); lamp.position = SIMD3<Float>(0, top - 0.8, -length * 0.4)
        lamp.components.set(PointLightComponent(color: PLWMath.ui(wash(0.5)), intensity: 12000, attenuationRadius: length)); root.addChild(lamp)
    }

    /// Floor, right wall, crown, left wall, inward normals, in runs so the corners stay hard.
    private static func sliceMesh(length: Float) -> MeshResource? {
        typealias P = (SIMD2<Float>, SIMD2<Float>)
        let h = width / 2, steps = 12
        var arc: [P] = []
        for k in 0...steps {
            let a = Float.pi * Float(k) / Float(steps)
            arc.append((SIMD2<Float>(cos(a) * h, wall + sin(a) * h), SIMD2<Float>(-cos(a), -sin(a))))
        }
        let floor: [P] = [(SIMD2(-h, 0), SIMD2(0, 1)), (SIMD2(h, 0), SIMD2(0, 1))]
        let right: [P] = [(SIMD2(h, 0), SIMD2(-1, 0)), (SIMD2(h, wall), SIMD2(-1, 0))]
        let left: [P] = [(SIMD2(-h, wall), SIMD2(1, 0)), (SIMD2(-h, 0), SIMD2(1, 0))]
        var b = PLWMeshBuilder(), run: Float = 0
        let z0 = -length / 2, z1 = length / 2
        for pts in [floor, right, arc, left] {
            for i in 0..<(pts.count - 1) {
                let (p, np) = pts[i], (q, nq) = pts[i + 1]
                let seg = simd_length(q - p), u0 = run / 3, u1 = (run + seg) / 3
                let n0 = SIMD3<Float>(np.x, np.y, 0), n1 = SIMD3<Float>(nq.x, nq.y, 0)
                b.quad(SIMD3<Float>(p.x, p.y, z0), SIMD3<Float>(q.x, q.y, z0), SIMD3<Float>(q.x, q.y, z1), SIMD3<Float>(p.x, p.y, z1),
                       normals: [n0, n1, n1, n0],
                       uvs: [SIMD2<Float>(u0, z0 / 3), SIMD2<Float>(u1, z0 / 3), SIMD2<Float>(u1, z1 / 3), SIMD2<Float>(u0, z1 / 3)])
                run += seg
            }
        }
        return b.mesh("plw.passage")
    }

    private static func shapes(length l: Float) -> [ShapeResource] {
        let h = width / 2, t: Float = 0.5, top = wall + h
        return [
            PLWSolid.box(SIMD3<Float>(width + 2 * t, t, l), at: SIMD3<Float>(0, -t / 2, 0)),
            PLWSolid.box(SIMD3<Float>(t, top, l), at: SIMD3<Float>(h + t / 2, top / 2, 0)),
            PLWSolid.box(SIMD3<Float>(t, top, l), at: SIMD3<Float>(-h - t / 2, top / 2, 0)),
            PLWSolid.box(SIMD3<Float>(width + 2 * t, t, l), at: SIMD3<Float>(0, top + t / 2, 0)),
            PLWSolid.box(SIMD3<Float>(width, top, t), at: SIMD3<Float>(0, top / 2, -l / 2)),
        ]
    }
}
