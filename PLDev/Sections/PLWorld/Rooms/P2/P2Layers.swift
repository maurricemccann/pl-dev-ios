import RealityKit
import simd

/// Page 2's two layers (S368 spec section 11): the cellar under the east side of a bay (a hole, a ramp down, a chamber, two hidden doors) and the ledge up the
/// west side of a bigger bay (a ramp, a ledge 6 m up, three of his marks to look at). Numbers are `PLWLookLayers` in PLDevCore, tested there. Built from page 1's
/// `P1Build` boxes. Names match what the look pass retints.
@MainActor enum P2Layers {
    typealias V = SIMD3<Float>
    typealias Lamp = P1Build.Lamp
    typealias Mark = (e: ModelEntity, at: V, looked: Float, lit: Bool)
    struct Built { var lamps: [Lamp] = [], doors: [P1Cellar.Door] = [], alcoveTile: ModelEntity?, marks: [Mark] = [] }

    /// His tile lit: a look is working, or the find is made.
    static func lit(_ m: PhysicallyBasedMaterial) -> PhysicallyBasedMaterial {
        var l = m
        l.emissiveColor = .init(color: P1Materials.ui([1, 0.8, 0.35]), texture: m.baseColor.texture); l.emissiveIntensity = 1.2
        return l
    }

    /// The cellar bay's floor: the strip is skipped there, so four boxes round the hole stand in (the path's tile laid across them).
    static func bayFloor(at c: V, sand: PhysicallyBasedMaterial, woven: PhysicallyBasedMaterial, into root: Entity) throws {
        let L = PLWLookLayers.self, (h0, h1) = L.holeU, (g0, g1) = L.holeW, wmax: Float = 9.5, umin: Float = -10.5
        let boxes: [(size: V, at: V)] = [
            (V(h0 - umin, 0.5, 2 * wmax), V((umin + h0) / 2, -0.25, 0)),            // everything west of the hole
            (V(h1 - h0, 0.5, wmax - g1), V((h0 + h1) / 2, -0.25, (g1 + wmax) / 2)),  // beside the hole, toward the start
            (V(h1 - h0, 0.5, wmax + g0), V((h0 + h1) / 2, -0.25, (g0 - wmax) / 2)),  // beside the hole, toward the exit
        ]
        for b in boxes { try P1Build.box(b.size, at: c + b.at, sand, name: "floor", into: root) }
        try P1Build.box(V(4.5, 0.03, 2 * wmax), at: c + V(0, 0.015, 0), woven, name: "path", metres: 2.5, into: root)
    }

    /// A chamber wall at `w` with a doorway at `u`: two stretches of rock and a blocker with one of his tiles on its chamber side. `inward` is +1 when the chamber lies toward +w.
    private static func wall(at c: V, w: Float, door u: Float, inward: Float, rock: PhysicallyBasedMaterial, tile m: PhysicallyBasedMaterial, into root: Entity) throws -> P1Cellar.Door {
        let L = PLWLookLayers.self, from = L.chamberU.0 - 0.4, to = L.chamberU.1 + 0.4, half = L.hiddenWidth / 2, h: Float = 5, t: Float = 0.4, y: Float = -2.3
        try P1Build.box(V(u - half - from, h, t), at: c + V((from + u - half) / 2, y, w), rock, name: "cavern", into: root)
        try P1Build.box(V(to - u - half, h, t), at: c + V((u + half + to) / 2, y, w), rock, name: "cavern", into: root)
        let blocker = try P1Build.box(V(L.hiddenWidth, h, t), at: c + V(u, y, w), rock, name: "cavern", into: root)
        let tile = ModelEntity(mesh: .generatePlane(width: 0.9, height: 0.55), materials: [m]); tile.name = "hiddenTile"
        let at = c + V(u, -3.4, w + inward * (t / 2 + 0.02))
        tile.position = at      // the box helper leaves its entity at the origin and offsets the mesh, so the tile's position is room-local too
        if inward < 0 { tile.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) }
        blocker.addChild(tile)
        return P1Cellar.Door(blocker: blocker, tile: tile, mark: at)
    }

    /// A walled passage behind a doorway: floor, two sides, an end and a roof. `w` is the chamber wall's outer face, `dir` +1 toward +w or -1 toward -w.
    private static func tunnel(at c: V, u: Float, from w: Float, dir: Float, sand: PhysicallyBasedMaterial, rock: PhysicallyBasedMaterial, into root: Entity) throws -> Lamp {
        let L = PLWLookLayers.self, len = L.hiddenLength, wd = L.hiddenWidth, d = L.cellarDepth, mid = w + dir * len / 2
        try P1Build.box(V(wd + 0.8, 0.5, len), at: c + V(u, -d - 0.25, mid), sand, name: "floor", into: root)
        for side: Float in [-1, 1] { try P1Build.box(V(0.4, 5, len), at: c + V(u + side * (wd / 2 + 0.2), -2.3, mid), rock, name: "cavern", into: root) }
        try P1Build.box(V(wd + 0.8, 5, 0.4), at: c + V(u, -2.3, w + dir * (len + 0.2)), rock, name: "cavern", into: root)
        try P1Build.box(V(wd + 0.8, 0.5, len + 0.4), at: c + V(u, -0.25, w + dir * (len + 0.4) / 2), rock, name: "cavern", into: root)
        return P1Build.lamp(at: c + V(u, -2, mid), lumens: 9_000, radius: 10, into: root)
    }

    /// The cellar, centred on the bay at `c`.
    static func cellar(at c: V, sand: PhysicallyBasedMaterial, rock: PhysicallyBasedMaterial, woven: PhysicallyBasedMaterial, into root: Entity) throws -> Built {
        let L = PLWLookLayers.self, (h0, h1) = L.holeU, (g0, g1) = L.holeW, (u0, u1) = L.chamberU, (w0, w1) = L.chamberW, d = L.cellarDepth
        let run = h1 - h0, len = (run * run + d * d).squareRoot(), tilt = atan(d / run), normal = V(sin(tilt), cos(tilt), 0)

        // the ramp: a slab leaning down the hole, its top running from the floor's edge (h0, 0) to the chamber floor (h1, -d)
        guard let r = P1Mesh.box(V(len, 0.5, g1 - g0), metres: 3).resource() else { throw P1Materials.Failure.missing("cellar ramp") }
        let ramp = ModelEntity(mesh: r, materials: [sand]); ramp.name = "ramp"
        ramp.position = c + V((h0 + h1) / 2, -d / 2, (g0 + g1) / 2) - normal * 0.25
        ramp.orientation = simd_quatf(angle: -tilt, axis: [0, 0, 1])
        ramp.components.set(CollisionComponent(shapes: [.generateBox(size: V(len, 0.5, g1 - g0))]))
        ramp.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        root.addChild(ramp)

        // the chamber floor and walls, the roof past the hole, and the two walls along the ramp
        let t: Float = 0.4, h: Float = 5, midY: Float = -2.3, midU = (u0 + u1) / 2, midW = (w0 + w1) / 2
        try P1Build.box(V(u1 - u0, 0.5, w1 - w0), at: c + V(midU, -d - 0.25, midW), sand, name: "floor", into: root)
        let walls: [(size: V, at: V)] = [
            (V(t, h, w1 - w0 + 2 * t), V(u1 + t / 2, midY, midW)),              // east
            (V(t, h, g0 - w0), V(u0 - t / 2, midY, (w0 + g0) / 2)),             // west, beside the ramp (toward the exit)
            (V(t, h, w1 - g1), V(u0 - t / 2, midY, (g1 + w1) / 2)),             // west, beside the ramp (toward the start)
            (V(run + 0.2, h, 0.3), V((h0 + h1) / 2, midY, g0 - 0.15)),          // the ramp's own sides, 0.2 m proud of the floor
            (V(run + 0.2, h, 0.3), V((h0 + h1) / 2, midY, g1 + 0.15)),
        ]
        for b in walls { try P1Build.box(b.size, at: c + b.at, rock, name: "cavern", into: root) }
        try P1Build.box(V(u1 + t - u0, 0.5, w1 - w0 + 2 * t), at: c + V((u0 + u1 + t) / 2, -0.25, midW), rock, name: "cavern", into: root)

        // the two hidden ways: toward the start (the third seed) and toward the exit (a quiet alcove)
        var out = Built()
        let north = try wall(at: c, w: w1 + t / 2, door: L.hiddenDoorU.north, inward: -1, rock: rock, tile: woven, into: root)
        let south = try wall(at: c, w: w0 - t / 2, door: L.hiddenDoorU.south, inward: 1, rock: rock, tile: woven, into: root)
        out.doors = [north, south]
        out.lamps = [P1Build.lamp(at: c + V((h0 + u0) / 2 + 4, -2, midW), lumens: 12_000, radius: 14, into: root),
                     P1Build.lamp(at: c + V(u1 - 5, -2, midW), lumens: 14_000, radius: 14, into: root, color: [1, 0.8, 0.5]),
                     P1Build.lamp(at: c + V((h0 + h1) / 2, -1, (g0 + g1) / 2), lumens: 8_000, radius: 10, into: root)]
        out.lamps.append(try tunnel(at: c, u: L.hiddenDoorU.north, from: w1 + t, dir: 1, sand: sand, rock: rock, into: root))
        out.lamps.append(try tunnel(at: c, u: L.hiddenDoorU.south, from: w0 - t, dir: -1, sand: sand, rock: rock, into: root))
        let tile = ModelEntity(mesh: .generatePlane(width: 0.9, height: 0.55), materials: [woven]); tile.name = "alcoveTile"     // on the exit-side tunnel's end wall
        tile.position = c + V(L.hiddenDoorU.south, -3.4, w0 - t - L.hiddenLength + 0.01)
        root.addChild(tile)
        out.alcoveTile = tile
        return out
    }

    /// The ledge, on the bay at `c`: a ramp up its west side, a block with a ledge on top, and three of his marks on the block's west face.
    static func ledge(at c: V, sand: PhysicallyBasedMaterial, rock: PhysicallyBasedMaterial, woven: PhysicallyBasedMaterial, into root: Entity) throws -> Built {
        let L = PLWLookLayers.self, H = L.ledgeHeight
        let a = c + V(L.rampFrom.u, 0, L.rampFrom.w), du = L.rampTo.u - L.rampFrom.u, dw = L.rampTo.w - L.rampFrom.w, run = L.rampRun
        let len = (run * run + H * H).squareRoot(), tilt = atan(H / run)
        let holder = Entity(); holder.position = a
        holder.orientation = simd_quatf(angle: atan2(-dw / run, du / run), axis: [0, 1, 0]) * simd_quatf(angle: tilt, axis: [0, 0, 1])     // +x runs up the ramp
        try P1Build.box(V(len, 0.5, L.rampWidth), at: V(len / 2, -0.25, 0), sand, name: "ramp", metres: 3, into: holder)
        root.addChild(holder)

        // the ledge: a rock block with its top 6 m up, level with the top of the ramp
        let (u0, u1) = L.ledgeU, (w0, w1) = L.ledgeW
        try P1Build.box(V(u1 - u0, H - 0.5, w1 - w0), at: c + V((u0 + u1) / 2, (H - 0.5) / 2, (w0 + w1) / 2), rock, name: "cavern", into: root)
        try P1Build.box(V(u1 - u0, 0.5, w1 - w0), at: c + V((u0 + u1) / 2, H - 0.25, (w0 + w1) / 2), sand, name: "ramp", into: root)
        // the west face carries the marks: a low stone back along the ledge's edge, his tile on it three times, each lit by a look
        try P1Build.box(V(0.4, 2.2, w1 - w0), at: c + V(u0 + 0.2, H + 1.1, (w0 + w1) / 2), rock, name: "cavern", into: root)
        var out = Built()
        for w in L.markW {
            let e = ModelEntity(mesh: .generatePlane(width: 0.9, height: 0.9), materials: [woven]); e.name = "ledgeMark"
            e.position = c + V(u0 + 0.42, H + 1.1, w); e.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])    // the plane's front turns from +z to +x
            root.addChild(e)
            out.marks.append((e, e.position, 0, false))
        }
        out.lamps = [P1Build.lamp(at: c + V(-3.5, H + 2.5, (w0 + w1) / 2), lumens: 12_000, radius: 12, into: root, color: [1, 0.8, 0.5]),
                     P1Build.lamp(at: c + V(-3, 3, 4.5), lumens: 9_000, radius: 10, into: root)]
        return out
    }
}
