import RealityKit
import simd

/// Small builders for page 1's newer parts (the tunnels, the root cellar, the hidden ways): a mesh with a true static shape, a box with a box shape.
@MainActor enum P1Build {
    typealias Lamp = (e: Entity, color: SIMD3<Float>, lumens: Float)

    @discardableResult static func solid(_ mesh: P1Mesh, _ m: any Material, name: String, into root: Entity) async throws -> ModelEntity {
        guard let r = mesh.resource() else { throw P1Materials.Failure.missing(name) }
        let e = ModelEntity(mesh: r, materials: [m]); e.name = name
        let shape = try await ShapeResource.generateStaticMesh(from: r)
        e.components.set(CollisionComponent(shapes: [shape]))
        e.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        root.addChild(e)
        return e
    }

    @discardableResult static func box(_ size: SIMD3<Float>, at c: SIMD3<Float>, _ m: any Material, name: String, metres: Float = 4, into root: Entity) throws -> ModelEntity {
        guard let r = P1Mesh.box(size, at: c, metres: metres).resource() else { throw P1Materials.Failure.missing(name) }
        let e = ModelEntity(mesh: r, materials: [m]); e.name = name
        e.components.set(CollisionComponent(shapes: [.generateBox(size: size).offsetBy(translation: c)]))
        e.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        root.addChild(e)
        return e
    }

    /// A warm point light on a bare entity, listed so the page look can scale it.
    static func lamp(at p: SIMD3<Float>, lumens: Float, radius: Float, into root: Entity, color: SIMD3<Float> = [0.9, 0.78, 0.6]) -> Lamp {
        var pl = PointLightComponent(); pl.color = P1Materials.ui(color); pl.intensity = lumens; pl.attenuationRadius = radius
        let e = Entity(); e.components.set(pl); e.position = p; root.addChild(e)
        return (e, color, lumens)
    }
}

/// The two long tunnels of page 1 (S368) and the halfway rest. The numbers (length, the S, the pits) are `PLWBirthRoute` in PLDevCore, tested there.
@MainActor enum P1Tubes {
    /// Both tunnels: a round tube 12 m across that leans in a gentle S, a floor that stops at each pit, a gold rim on each pit edge, and lamps along them.
    static func build(into root: Entity, mats: P1Materials) async throws -> [P1Build.Lamp] {
        let T = PLWBirthRoute.self, R = T.tubeR
        var lamps: [P1Build.Lamp] = []
        for side: Float in [1, -1] {
            let line = T.tube(side: side), total = T.length(line)
            let pts: [PLWPoint] = [(0, 0, side * (T.caveR - 0.5))] + line        // starts inside the dome so no seam shows at the mouth
            let n = pts.count - 1, len = T.length(pts)
            var tube = P1Mesh()
            tube.grid(n, 40, facing: { j, _, c in SIMD3<Float>(pts[j].x, 0, c.z) - c }) { j, i in
                let a = Float(i) / 40 * 2 * .pi, p = pts[j]
                return ([p.x + sin(a) * R, cos(a) * R, p.z], [Float(i) / 40 * 2 * .pi * R / 4, Float(j) / Float(n) * len / 4])
            }
            try await P1Build.solid(tube, mats.tunnel, name: side > 0 ? "tunnelEntry" : "tunnelExit", into: root)

            // the floor: the cave's own floor box covers the first 2 m, then pieces with the pits left out
            for (k, piece) in T.pieces(line, gaps: [(0, 2)] + T.pits).enumerated() {
                let path = piece.map { SIMD3<Float>($0.x, -0.25, $0.z) }
                try await P1Build.solid(.sweep(path, section: P1Mesh.slab, scale: { _ in [R + 0.2, 0.25] }, metres: 4), mats.floor, name: "tunnelFloor\(k)", into: root)
            }

            // a gold rim on each pit edge, across the whole floor: it closes the open end of the floor and shows where the ground stops
            for (a, b) in T.pits {
                for (s, inward) in [(a, Float(-1)), (b, Float(1))] {
                    let m = T.along(line, s / total), h = SIMD3<Float>(m.heading.x, 0, m.heading.z)
                    guard let r = P1Mesh.box([2 * R + 0.5, 0.62, 0.3], metres: 2).resource() else { throw P1Materials.Failure.missing("pit rim") }
                    let rim = ModelEntity(mesh: r, materials: [mats.polished]); rim.name = "pitRim"
                    rim.position = SIMD3<Float>(m.point.x, -0.22, m.point.z) + h * (0.15 * inward)
                    rim.orientation = simd_quatf(angle: atan2(h.x, h.z), axis: [0, 1, 0])
                    root.addChild(rim)
                }
            }

            for s: Float in [10, 24, 38] {          // lamps: the tunnels are long and the stone is dark
                let m = T.along(line, s / total)
                lamps.append(P1Build.lamp(at: [m.point.x, 3.6, m.point.z], lumens: 14_000, radius: 18, into: root))
            }
        }
        return lamps
    }

    /// The halfway rest: a ring of gold set in the floor and a small warm lamp above it.
    static func rest(into root: Entity, mats: P1Materials) throws -> [P1Build.Lamp] {
        let h = PLWBirthRoute.half.point
        let ring = P1Mesh.sweep((0...64).map { k in let t = Float(k) / 64 * 2 * .pi; return [h.x + sin(t) * 1.3, 0.03, h.z + cos(t) * 1.3] }, section: P1Mesh.circle(10), scale: { _ in [0.06, 0.04] }, metres: 1)
        guard let r = ring.resource() else { throw P1Materials.Failure.missing("rest ring") }
        let e = ModelEntity(mesh: r, materials: [mats.polished]); e.name = "restRing"; root.addChild(e)
        let bulb = ModelEntity(mesh: .generateSphere(radius: 0.16), materials: [mats.orb]); bulb.name = "restLamp"; bulb.position = [h.x, 1.4, h.z]
        root.addChild(bulb)
        return [P1Build.lamp(at: [h.x, 1.6, h.z], lumens: 7_000, radius: 9, into: root, color: [1, 0.82, 0.45])]
    }
}
