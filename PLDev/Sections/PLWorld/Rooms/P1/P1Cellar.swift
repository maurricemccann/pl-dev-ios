import RealityKit
import simd

/// Page 1's below-ground layer (S368): the root cellar. A hole in the east floor, a ramp down it (about 29 degrees, visible from the cave), and a chamber
/// 20 m by 12 m, 4.5 m below the floor, with the second seed at its east end. The numbers are `PLWBirthLayers` in PLDevCore, tested there.
/// Names match what the room's look pass retints: "floor" (flagstone), "cavern" (rock) and "ramp" (sand).
@MainActor enum P1Cellar {
    static func v(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { SIMD3<Float>(x, y, z) }

    /// The cave floor with the hole cut out: four boxes round it (the floor is 52 m square, 0.5 m thick, top at y = 0).
    static func floor(into root: Entity, mats: P1Materials) throws {
        let L = PLWBirthLayers.self, (x0, x1) = L.holeX, (z0, z1) = L.holeZ
        let boxes: [(size: SIMD3<Float>, at: SIMD3<Float>)] = [
            (v(x0 + 26, 0.5, 52), v((x0 - 26) / 2, -0.25, 0)),                        // everything west of the hole
            (v(26 - x1, 0.5, 52), v((x1 + 26) / 2, -0.25, 0)),                        // the strip east of it
            (v(x1 - x0, 0.5, z0 + 26), v((x0 + x1) / 2, -0.25, (-26 + z0) / 2)),      // in line with the hole: the south side
            (v(x1 - x0, 0.5, 26 - z1), v((x0 + x1) / 2, -0.25, (z1 + 26) / 2)),       // and the north side
        ]
        for b in boxes { try P1Build.box(b.size, at: b.at, mats.floor, name: "floor", into: root) }
    }

    /// A hidden doorway: the rock that blocks it with one of his tiles on its chamber side, and where that tile is (room-local).
    struct Door { let blocker: ModelEntity, tile: ModelEntity, mark: SIMD3<Float>; var looked: Float = 0, lit = false, open = false }

    /// His tile, lit: the look is working, or the find is made.
    static func lit(_ mats: P1Materials) -> PhysicallyBasedMaterial {
        var m = mats.tier
        m.emissiveColor = .init(color: P1Materials.ui([1, 0.8, 0.35]), texture: m.baseColor.texture); m.emissiveIntensity = 1.2
        return m
    }

    /// A chamber wall at `z` with a doorway at `x`: two stretches of rock and a blocker. `inward` is +1 when the chamber lies toward +z.
    private static func wall(z: Float, door x: Float, inward: Float, mats: P1Materials, into root: Entity) throws -> Door {
        let L = PLWBirthLayers.self, from = L.chamberX.0 - 0.4, to = L.chamberX.1 + 0.4, half = L.hiddenWidth / 2, h: Float = 5, w: Float = 0.4, y: Float = -2.3
        try P1Build.box(v(x - half - from, h, w), at: v((from + x - half) / 2, y, z), mats.rock, name: "cavern", into: root)
        try P1Build.box(v(to - x - half, h, w), at: v((x + half + to) / 2, y, z), mats.rock, name: "cavern", into: root)
        let blocker = try P1Build.box(v(L.hiddenWidth, h, w), at: v(x, y, z), mats.rock, name: "cavern", into: root)
        let tile = ModelEntity(mesh: .generatePlane(width: 0.9, height: 0.55), materials: [mats.tier]); tile.name = "hiddenTile"
        let at = v(x, -3.4, z + inward * (w / 2 + 0.02))
        tile.position = at
        if inward < 0 { tile.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) }       // planes face +z: turn it to face the chamber
        blocker.addChild(tile)
        return Door(blocker: blocker, tile: tile, mark: at)
    }

    /// A walled passage behind a doorway: floor, two sides, an end and a roof. `z` is the chamber wall's outer face, `dir` +1 north or -1 south.
    private static func tunnel(x: Float, from z: Float, dir: Float, mats: P1Materials, into root: Entity) throws -> P1Build.Lamp {
        let L = PLWBirthLayers.self, len = L.hiddenLength, wd = L.hiddenWidth, d = L.cellarDepth
        let mid = z + dir * len / 2
        try P1Build.box(v(wd + 0.8, 0.5, len), at: v(x, -d - 0.25, mid), mats.floor, name: "floor", into: root)
        for side: Float in [-1, 1] { try P1Build.box(v(0.4, 5, len), at: v(x + side * (wd / 2 + 0.2), -2.3, mid), mats.rock, name: "cavern", into: root) }
        try P1Build.box(v(wd + 0.8, 5, 0.4), at: v(x, -2.3, z + dir * (len + 0.2)), mats.rock, name: "cavern", into: root)
        try P1Build.box(v(wd + 0.8, 0.5, len + 0.4), at: v(x, -0.25, z + dir * (len + 0.4) / 2), mats.rock, name: "cavern", into: root)
        return P1Build.lamp(at: v(x, -2, mid), lumens: 9_000, radius: 10, into: root)
    }

    static func build(into root: Entity, mats: P1Materials) throws -> (lamps: [P1Build.Lamp], doors: [Door], alcoveTile: ModelEntity) {
        let L = PLWBirthLayers.self, (x0, x1) = L.holeX, (z0, z1) = L.holeZ, (cx0, cx1) = L.chamberX, (cz0, cz1) = L.chamberZ
        let d = L.cellarDepth

        // the ramp: a slab leaning down the hole, its top running from the floor's edge (15, 0) to the chamber floor (23, -4.5)
        let run = x1 - x0, len = (run * run + d * d).squareRoot(), tilt = atan(d / run)
        let normal = SIMD3<Float>(sin(tilt), cos(tilt), 0)
        guard let r = P1Mesh.box(v(len, 0.5, z1 - z0), metres: 3).resource() else { throw P1Materials.Failure.missing("cellar ramp") }
        let ramp = ModelEntity(mesh: r, materials: [mats.sand]); ramp.name = "ramp"
        ramp.position = v((x0 + x1) / 2, -d / 2, (z0 + z1) / 2) - normal * 0.25
        ramp.orientation = simd_quatf(angle: -tilt, axis: [0, 0, 1])
        ramp.components.set(CollisionComponent(shapes: [.generateBox(size: v(len, 0.5, z1 - z0))]))
        ramp.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        root.addChild(ramp)

        // the chamber floor and its walls (rock), the ceiling past the cave floor's own edge, and the two walls along the ramp
        let w: Float = 0.4, h: Float = 5, midY: Float = -2.3, midX = (cx0 + cx1) / 2
        let midZ = (cz0 + cz1) / 2
        try P1Build.box(v(cx1 - cx0, 0.5, cz1 - cz0), at: v(midX, -d - 0.25, midZ), mats.floor, name: "floor", into: root)
        let walls: [(size: SIMD3<Float>, at: SIMD3<Float>)] = [
            (v(w, h, cz1 - cz0 + 2 * w), v(cx1 + w / 2, midY, midZ)),                 // east
            (v(w, h, z0 - cz0), v(cx0 - w / 2, midY, (cz0 + z0) / 2)),                // west, south of the ramp
            (v(w, h, cz1 - z1), v(cx0 - w / 2, midY, (z1 + cz1) / 2)),                // west, north of the ramp
            (v(run + 0.2, h, 0.3), v((x0 + x1) / 2, midY, z0 - 0.15)),                // the ramp's own sides, 0.2 m proud of the floor
            (v(run + 0.2, h, 0.3), v((x0 + x1) / 2, midY, z1 + 0.15)),
        ]
        for b in walls { try P1Build.box(b.size, at: b.at, mats.rock, name: "cavern", into: root) }
        try P1Build.box(v(cx1 + w - 26, 0.5, cz1 - cz0 + 2 * w), at: v((26 + cx1 + w) / 2, -0.25, midZ), mats.rock, name: "cavern", into: root)

        // the two hidden ways: north (the third seed) and south (a quiet alcove)
        let north = try wall(z: cz1 + w / 2, door: L.hiddenDoorX.north, inward: -1, mats: mats, into: root)
        let south = try wall(z: cz0 - w / 2, door: L.hiddenDoorX.south, inward: 1, mats: mats, into: root)
        var lamps = [P1Build.lamp(at: v((cx0 + x1) / 2 + 4, -2, midZ), lumens: 12_000, radius: 14, into: root),
                     P1Build.lamp(at: v(cx1 - 5, -2, midZ), lumens: 14_000, radius: 14, into: root, color: [1, 0.8, 0.5]),
                     P1Build.lamp(at: v((x0 + x1) / 2, -1, (z0 + z1) / 2), lumens: 8_000, radius: 10, into: root)]
        lamps.append(try tunnel(x: L.hiddenDoorX.north, from: cz1 + w, dir: 1, mats: mats, into: root))
        lamps.append(try tunnel(x: L.hiddenDoorX.south, from: cz0 - w, dir: -1, mats: mats, into: root))
        let tile = ModelEntity(mesh: .generatePlane(width: 0.9, height: 0.55), materials: [mats.tier]); tile.name = "alcoveTile"     // on the south tunnel's end wall
        tile.position = v(L.hiddenDoorX.south, -3.4, cz0 - w - L.hiddenLength + 0.01)
        root.addChild(tile)
        return (lamps, [north, south], tile)
    }
}
