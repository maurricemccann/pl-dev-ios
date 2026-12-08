import RealityKit
import UIKit
import simd

/// v1's three worlds as the free-play regions: The Practice (forest), The Weight (city), The House (hall). Each holds one Truth: find its three glyphs, then ACT at the chest.
/// Local frame: in at the origin facing -Z, a 60 m square, the chest at z = -50.
@MainActor final class PLWRoomRegion: PLWDRoom {
    private var lid: Entity?, glow: Entity?, swing: Float = 0, told = false, live = true
    private let chest = V3(0, 0, -50)

    init(region: PLWArea) { super.init(region) }

    private var truth: String {
        switch id {
        case .forest: return "Prepared for luxury."
        case .city: return "You are in control of your reality."
        default: return "What persists in the mind becomes your reality."
        }
    }
    /// Seeded 0...1, the same every visit.
    private func rnd(_ n: Int) -> Float { let v = sin(Float(n) * 12.9898) * 43758.547; return v - v.rounded(.down) }

    override func build() async {
        let tile = await PLWD.texture("plw-tile", "P5")
        let groundHex: UInt32 = id == .forest ? 0x2E6B52 : id == .city ? 0x4A3038 : 0xB98A3C
        let wallHex: UInt32 = id == .forest ? 0x1F5A4A : id == .city ? 0x5A2630 : 0xD8B26A
        let ground = PLWDSkin(hex: groundHex, rough: 0.9, tex: tile, uv: [12, 12], pageMix: 0.25)
        let wall = PLWDSkin(hex: wallHex, rough: 0.85, tex: tile, uv: [10, 2], pageMix: 0.3)
        box([62, 1, 62], ground, at: [0, -0.5, -30], round: 0)
        for x in [Float(-30.5), 30.5] { box([1, 12, 62], wall, at: [x, 6, -30], round: 0) }
        box([62, 12, 1], wall, at: [0, 6, -60.5], round: 0)
        for x in [Float(-18.5), 18.5] { box([25, 12, 1], wall, at: [x, 6, 0.5], round: 0) }
        box([4, 0.04, 46], PLWDSkin(hex: 0xE8D6A8, rough: 0.6, tex: tile, uv: [1, 12]), at: [0, 0.02, -24], solid: false, round: 0)     // the road in his tile
        sun(2200, from: [20, 40, 10], toward: [0, 0, -30], color: 0xFFF0D0)

        let wallX: Float, y: Float, zs: [Float]
        switch id {
        case .forest: await forest(); wallX = 29.9; y = 4.5; zs = [-14, -30, -46]
        case .city: city(); wallX = 7.9; y = 5; zs = [-12, -27, -42]
        default: hall(); wallX = 29.9; y = 5; zs = [-10, -22, -34, -46]
        }
        hang(zs.flatMap { z -> [(V3, Float)] in [(V3(-wallX, y, z), Float.pi / 2), (V3(wallX, y, z), -Float.pi / 2)] })

        // the chest and its Truth
        let gold = PLWDSkin(hex: 0xE8B21A, rough: 0.28, metal: 0.9)
        box([2, 0.9, 1.3], gold, at: chest + [0, 0.45, 0])
        let hinge = Entity(); hinge.position = chest + [0, 0.9, -0.65]; root.addChild(hinge); lid = hinge
        box([2.05, 0.3, 1.35], gold, at: [0, 0.15, 0.65], solid: false, to: hinge)
        glow = point(40_000, radius: 10, at: chest + [0, 1.6, 0.2], color: 0xFFD25A)
        let font = UIFont(name: "MaurriceMccannPsychedHandw-Rg", size: 1.5) ?? .systemFont(ofSize: 1.5)
        let word = ModelEntity(mesh: .generateText(truth, extrusionDepth: 0.08, font: font), materials: [UnlitMaterial(color: .world(0xE8B21A))])
        let mid = word.visualBounds(relativeTo: nil).center
        word.position = V3(-mid.x, 7, -59.6); root.addChild(word)

        port("start", at: [0, 0, -2])
        route = [[0, 0, -2], [0, 0, -25], [0, 0, chest.z + 2.6]]
        triggers = [PLWTrigger(id: "region.chest", center: chest + [0, 1, 1.5], yaw: 0, halfExtents: [2.5, 2, 2.5])]
        swing = momentDone ? 1 : 0; setLid()
    }

    private func forest() async {
        let bark = PLWDSkin(hex: 0x6B4A32, rough: 0.95), leaf = [PLWDSkin(hex: 0x2F9E82, rough: 1, pageMix: 0.3), PLWDSkin(hex: 0x4DA6A2, rough: 1, pageMix: 0.2)]
        let trunk = PLWD.tubeRows(PLWD.spline([[0, -0.2, 0], [0.35, 2, 0.1], [-0.25, 4, -0.1], [0.2, 6, 0]], per: 5), radius: { 0.45 - 0.22 * $0 }, sides: 8)   // a trunk that bends like his line
        let ball: [[V3]] = (0...8).map { r in                                // a crown, 224 triangles
            let t = Float(r) / 8 * .pi
            return (0...16).map { c -> V3 in let a = Float(c) / 16 * 2 * .pi; return [cos(a) * sin(t), -cos(t), sin(a) * sin(t)] }
        }
        var trunks: [[[V3]]] = [], crowns: [[[[V3]]]] = [[], []]             // the whole forest is three draws, not two a tree
        for n in 0..<42 {
            let x = (rnd(n) - 0.5) * 54, z = -5 - rnd(n + 100) * 52
            let p = V3(x, 0, z)
            if abs(x) < 5 || flat(p, chest) < 8 || flat(p, [-20, 0, -36]) < 7 || flat(p, [16, 0, -16]) < 2 || flat(p, [20, 0, -44]) < 2 { continue }
            let q = simd_quatf(angle: rnd(n + 200) * 6.28, axis: [0, 1, 0]), k = 1.6 + rnd(n + 300) * 1.3
            let size: V3 = [k, k * 0.8, k], top: V3 = p + q.act(V3(0.2, 6.4, 0))
            trunks.append(trunk.map { row in row.map { v -> V3 in p + q.act(v) } })
            crowns[n % 2].append(ball.map { row in row.map { v -> V3 in top + v * size } })
            let shape = ShapeResource.generateCapsule(height: 6, radius: 0.45), solid = Entity()
            solid.position = p + [0, 3, 0]
            solid.components.set(CollisionComponent(shapes: [shape], isStatic: true))
            solid.components.set(PhysicsBodyComponent(shapes: [shape], mass: 1, mode: .static))
            root.addChild(solid)
        }
        add(await PLWD.ribbons(trunks), bark)
        for i in 0..<2 { add(await PLWD.ribbons(crowns[i]), leaf[i]) }
        let log = PLWDSkin(hex: 0x7A5236, rough: 0.9)
        for k in 0..<6 { let h = Float(k + 1) * 0.36; box([2.6, h, 1.2], log, at: [-20, h / 2, -33 - Float(k) * 1.2]) }      // steps up a log stack
        key(0, .glyphGuy, at: [16, 1.2, -16]); key(1, .smiley, at: [-20, 3.4, -39]); key(2, .loveYourself, at: [20, 1.2, -44])
    }

    private func city() {
        let brick = PLWDSkin(hex: 0x6A2A32, rough: 0.85, pageMix: 0.3), lit = PLWDSkin(hex: 0xFFD890, rough: 0.6, glow: 0xFFC060, glowK: 1.4)
        for side in [Float(-1), 1] {
            for (n, z) in [Float(-12), -27, -42].enumerated() {
                let h = 10 + rnd(n + (side > 0 ? 7 : 0)) * 8
                box([10, h, 11], brick, at: [side * 13, h / 2, z], round: 0)
                for wy in [Float(1.4), 8.6] { for col in -1...1 { box([0.1, 1.2, 1], lit, at: [side * 7.95, wy, z + Float(col) * 3.4], solid: false) } }   // the middle row is his art
            }
        }
        let iron = PLWDSkin(hex: 0x3A2A30, rough: 0.5, metal: 0.4)
        for k in 0..<14 { let h = Float(k + 1) * 0.36; box([2.4, h, 0.9], iron, at: [22, h / 2, -20 - Float(k) * 0.9], round: 0) }       // the stair behind the east block
        box([5, 5.04, 5], iron, at: [22, 2.52, -34.6], round: 0)
        for z in [Float(-6), -19.5, -34.5] { box([0.2, 5, 0.2], iron, at: [5.2, 2.5, z]); point(30_000, radius: 12, at: [5.2, 5.2, z], color: 0xFFB060) }
        key(0, .money, at: [-23, 1.2, -20]); key(1, .moneyGrin, at: [22, 6.2, -35]); key(2, .glyphGuy, at: [-16, 1.2, -52])
    }

    private func hall() {
        let stone = PLWDSkin(hex: 0xEAD29A, rough: 0.4, pageMix: 0.2), gold = PLWDSkin(hex: 0xE8B21A, rough: 0.3, metal: 0.8)
        for x in [Float(-12), 12] {
            for z in stride(from: Float(-8), through: -50, by: -8.4) {
                add(.generateCylinder(height: 12, radius: 0.9), stone, at: [x, 6, z], shape: .generateCapsule(height: 13.8, radius: 0.9))
                add(.generateCylinder(height: 0.5, radius: 1.3), gold, at: [x, 11.6, z])
            }
        }
        for k in 0..<10 { let h = Float(k + 1) * 0.36; box([3, h, 1.1], stone, at: [-22, h / 2, -20 - Float(k) * 1.1], round: 0) }
        box([7, 3.6, 7], stone, at: [-22, 1.8, -33.9], round: 0)
        point(60_000, radius: 22, at: [0, 9, -25], color: 0xFFC860)
        key(0, .loveYourself, at: [21, 1.2, -16]); key(1, .povertyToLuxury, at: [-22, 4.8, -34.5]); key(2, .smiley, at: [21, 1.2, -50])
    }

    /// His archive, set flush in the walls. It arrives after the room; offline the walls stay plain.
    private func hang(_ spots: [(V3, Float)]) {
        let start = id.rawValue * 37
        Task { @MainActor [weak self] in
            await WorldArchive.shared.load(model: AppModel.shared)
            let all = WorldArchive.shared.pieces
            guard !all.isEmpty else { return }
            for (k, s) in spots.enumerated() {
                guard let url = all[(start + k * 53) % all.count].thumbURL, let tex = await WorldTextures.load(url) else { continue }
                guard let self, self.live else { return }
                let fit = min(6 / Float(max(1, tex.width)), 4.5 / Float(max(1, tex.height)))
                var m = UnlitMaterial(); m.color = .init(tint: .white, texture: .init(tex))
                let e = ModelEntity(mesh: .generatePlane(width: Float(tex.width) * fit, height: Float(tex.height) * fit), materials: [m])
                e.position = s.0; e.orientation = simd_quatf(angle: s.1, axis: [0, 1, 0]); self.root.addChild(e)
            }
        }
    }

    private func setLid() {
        lid?.orientation = simd_quatf(angle: -1.9 * swing, axis: [1, 0, 0])
        if let glow { level(glow, swing) }
    }

    override func restore(_ save: PLWSave) { super.restore(save); if momentDone { swing = 1; setLid() } }
    override func unload() { live = false; super.unload() }

    override func tick(_ f: PLWFrame) -> [PLWCommand] {
        var out: [PLWCommand] = []
        if momentDone, swing < 1 { swing = min(1, swing + f.dt * 0.8); setLid() }
        let near = flat(f.position, chest) < 3.2
        if near, f.actPressed, !momentDone {
            let left = 3 - f.save.glyphs.filter { $0.page == id }.count
            if left <= 0 { out += finish() + [.caption(truth)] } else { out.append(.caption(left == 1 ? "One glyph left to find." : "\(left) glyphs left to find.")) }
        } else if near, !momentDone, !told { told = true; out.append(.caption("Press ACT to open the chest.")) }
        return out
    }
}
