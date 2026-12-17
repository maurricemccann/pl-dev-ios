import Foundation
import RealityKit
import UIKit
import simd

// PLWRoomHub: the Paradise hub (lane B). A green disc of radius 330 m with his curve strokes as the water-dark lines on it, a moat to 366, an inner ridge
// to 390 cut by eleven roofed doors (the tunnels are PLWPassage; every size here is times PLWRing.k), a 36 m green causeway over the moat at the south entrance, one page-coloured
// spoke per door, and the Heart (his gold heart mark) over a gold pedestal. Local frame = world frame: the hub sits at the origin, never moved by the layout.
// His ruling: strokes OR clearance, never both, so the disc carries only the solid strokes. Everything walkable has static collision.

@MainActor final class PLWRoomHub: PLWRoom {
    let id: PLWArea = .hub
    let root = Entity()
    private(set) var ports: [String: Transform] = [:]
    private(set) var route: [SIMD3<Float>] = []
    private(set) var triggers: [PLWTrigger] = []
    let glyphs: [PLWGlyphPlacement] = []

    /// Metres of ground per repeat of his curve tile on the disc (tunable: the strokes read as a river system at this size; his drawing shows about 3 repeats across).
    static let strokeMetres: Float = 110 * PLWRing.k
    static let innerRidgeHeight: Float = 9
    private static let doorHalfAngle: Float = 5 / ((PLWRing.moatOuter + PLWRing.ridgeOuter) / 2) * 180 / .pi     // 5 m at the ridge's middle: half of the 10 m door opening
    private static let causewayHalf: Float = 6 / ((PLWRing.hubRadius + PLWRing.moatOuter) / 2) * 180 / .pi      // 18 m at the moat's middle: half of the 36 m causeway
    private static let r = PLWRing.hubRadius, mo = PLWRing.moatOuter

    private let tints = PLWTintBook()
    private var heart: Entity?
    private var spokes: [Int: Entity] = [:]
    private var loaded = false
    private var crowd: PLWCrowd?
    private var run: PLWMarbleRun?, play: PLWPlayground?, home: ModelEntity?
    private var house = Entity(), houseKey = ""     // his own house, grown by what page 1 sent home (design phase 1)

    init() {
        root.name = "plw.hub"
        ports["start"] = Transform(scale: .one, rotation: PLWMath.rot(0), translation: PLWMath.world(Self.r * 0.6, 180))
        ports["gap"] = ports["start"]
        ports["exit"] = Transform(scale: .one, rotation: PLWMath.rot(0), translation: SIMD3<Float>(0, 0, 16))
        for p in 1...11 {
            let th = PLWRing.centerAngle(page: p)
            ports["door\(p)"] = Transform(scale: .one, rotation: PLWMath.rot(PLWMath.yaw(facing: -PLWMath.world(1, th))), translation: PLWMath.world(Self.r - 10, th))
        }
        route = [PLWMath.world(Self.r * 0.6, 180), SIMD3<Float>(0, 0, 8)]
        triggers = [PLWTrigger(id: "hub.arrive", center: PLWMath.world((Self.r + Self.mo) / 2, 180, y: 1.5), yaw: 0, halfExtents: SIMD3<Float>(8, 3, 8))]
        for p in 1...11 {
            let th = PLWRing.centerAngle(page: p)
            triggers.append(PLWTrigger(id: "hub.door.\(p)", center: PLWMath.world(Self.r - 5, th, y: 1.5), yaw: PLWMath.yaw(facing: PLWMath.world(1, th)), halfExtents: SIMD3<Float>(5, 3, 3)))
        }
    }

    // MARK: PLWRoom

    func load() async throws {
        guard !loaded else { return }
        loaded = true
        tints.tile = await PLWTintBook.loadTile()
        await disc()
        await moat()
        await innerRidge()
        spokesAndMats()
        await plaza()
        doors()
        gallery()
        let c = PLWCrowd(); crowd = c; root.addChild(c.root)
        Task { await c.load() }
        let m = PLWMarbleRun(); run = m; m.root.position = PLWMath.world(37, 165); root.addChild(m.root)
        await m.build()
        let g = PLWPlayground(); play = g; root.addChild(g.root)
        await g.build(tints)
        let dream = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [await PLWDreamLook.material()])     // home, over the Heart, once it is embraced
        dream.position.y = 8.6; dream.isEnabled = false; root.addChild(dream); home = dream
    }

    func restore(_ save: PLWSave) {
        home?.isEnabled = save.completed.contains(.p11)
        for (p, e) in spokes { e.isEnabled = !PLWGating.enforced || p == 1 || save.reached.contains(PLWArea(rawValue: p) ?? .p1) }
        growHouse(save)
    }

    /// House v0: a plot with one room from the first seed of page 1, a garden from the second, a gold door between them from the third, and the art piece a won
    /// pack carried home once it is opened (his plate hung in the room). Patterns of rooms only, nothing drawn: boxes and his own page colour.
    private func growHouse(_ save: PLWSave) {
        let seeds = save.glyphs.filter { $0.page == .p1 }.count
        let piece = zip(PLWBirthPlay.packMarks, PLWBirthPlay.packKeys).contains { save.marks.contains($0) && !(save.packKeys ?? []).contains($1) }
        let key = "\(seeds)\(piece)"
        guard key != houseKey || house.parent == nil else { return }
        houseKey = key
        house.removeFromParent(); house = Entity(); house.name = "plw.hub.house"
        house.position = PLWMath.world(26, 135); root.addChild(house)
        func box(_ size: SIMD3<Float>, _ at: SIMD3<Float>, _ rgb: SIMD3<Float>, glow: Float = 0, _ name: String) {
            let e = tints.make(MeshResource.generateBox(size: size), rgb: rgb, rough: 0.8, glow: glow, name: name); e.position = at; house.addChild(e)
        }
        let cream = SIMD3<Float>(0.93, 0.88, 0.74), gold = SIMD3<Float>(0.85, 0.65, 0.18), page = PLWMath.rgb(PLWRing.pageHex[0])
        box([10, 0.1, 10], [0, 0.05, 0], [0.86, 0.80, 0.62], "plw.hub.house.plot")
        guard seeds >= 1 else { return }
        box([4, 0.06, 4], [-2.2, 0.13, 0], cream, "plw.hub.house.floor")
        box([4, 2.4, 0.2], [-2.2, 1.3, -2], cream, "plw.hub.house.wallback"); box([0.2, 2.4, 4], [-4.2, 1.3, 0], cream, "plw.hub.house.wallwest")
        if seeds >= 3 {      // the door between the room and the garden: a gap in the east wall under a gold frame
            box([0.2, 2.4, 1.4], [-0.2, 1.3, -1.3], cream, "plw.hub.house.wallnorth"); box([0.2, 2.4, 1.4], [-0.2, 1.3, 1.3], cream, "plw.hub.house.wallsouth")
            box([0.26, 0.2, 1.4], [-0.2, 2.1, 0], gold, glow: 0.4, "plw.hub.house.lintel")
            box([0.26, 2.0, 0.14], [-0.2, 1.1, -0.64], gold, glow: 0.4, "plw.hub.house.jamb1"); box([0.26, 2.0, 0.14], [-0.2, 1.1, 0.64], gold, glow: 0.4, "plw.hub.house.jamb2")
        } else { box([0.2, 2.4, 4], [-0.2, 1.3, 0], cream, "plw.hub.house.walleast") }
        if seeds >= 2 {      // the garden: a green patch with a bed of small blooms in his page colour
            box([3.4, 0.06, 4], [2.6, 0.13, 0], [0.30, 0.64, 0.46], "plw.hub.house.garden")
            for k in 0..<9 {
                let b = tints.make(MeshResource.generateSphere(radius: 0.17), rgb: page, rough: 0.5, glow: 0.3, name: "plw.hub.house.bloom\(k)")
                b.position = [1.2 + Float(k % 3) * 1.1, 0.35, -1.2 + Float(k / 3) * 1.2]; house.addChild(b)
            }
        }
        if piece, let url = PLWBook.plateURL(1) {
            Task { @MainActor [weak house = self.house] in
                guard let tex = try? await TextureResource(contentsOf: url), let house else { return }
                let w: Float = 1.8, h = w * Float(tex.height) / Float(max(1, tex.width))
                var m = UnlitMaterial(); m.color = .init(tint: .white, texture: .init(tex))
                let frame = ModelEntity(mesh: .generatePlane(width: w + 0.16, height: h + 0.16), materials: [UnlitMaterial(color: .black)]); frame.position = [-2.2, 1.35, -1.86]
                let art = ModelEntity(mesh: .generatePlane(width: w, height: h), materials: [m]); art.position = [0, 0, 0.01]; frame.addChild(art); house.addChild(frame)
            }
        }
    }

    func step(_ frame: PLWFrame) -> [PLWCommand] {
        heart?.transform.rotation = simd_quatf(angle: frame.dt * 0.25, axis: SIMD3<Float>(0, 1, 0)) * (heart?.transform.rotation ?? simd_quatf())   // slow turn
        home?.orientation = simd_quatf(angle: frame.dt * 0.4, axis: SIMD3<Float>(0, 1, 0)) * (home?.orientation ?? simd_quatf())
        var out = crowd?.step(frame.position, dt: frame.dt) ?? []
        if let run { out += run.step(frame.position - run.root.position, act: frame.actPressed, dt: frame.dt) { crowd?.line() } }
        if let play { out += play.step(frame.position, act: frame.actHeld, dt: frame.dt) }
        return out
    }

    func receive(_ event: PLWTriggerEvent) -> [PLWCommand] {
        guard event.phase == .entered else { return [] }
        if event.id == "hub.arrive" { return [.checkpoint(.hub, port: "start")] }
        if event.id.hasPrefix("hub.door."), let n = Int(event.id.dropFirst(9)), (1...11).contains(n) { return [.checkpoint(.hub, port: "door\(n)")] }   // respawn at the door he came back through
        return []
    }

    func apply(_ look: PLWLook) { tints.retint(look.saturation) }

    func unload() {
        root.children.removeAll()
        crowd?.root.removeFromParent(); crowd = nil; run = nil; play = nil; home = nil; heart = nil; spokes = [:]; loaded = false; houseKey = ""; house = Entity()
    }

    // MARK: build

    private func add(_ b: PLWMeshBuilder, _ name: String, rgb: SIMD3<Float>, textured: Bool = false, rough: Float = 0.92, metal: Float = 0, glow: Float = 0,
                     opacity: Float = 1, fixed: Bool = false, collide: Bool = true) async {
        guard let mesh = b.mesh(name) else { return }
        let e = tints.make(mesh, rgb: rgb, textured: textured, rough: rough, metal: metal, glow: glow, opacity: opacity, fixed: fixed, name: name)
        if collide, let s = await PLWSolid.mesh(mesh) { PLWSolid.make(e, shapes: [s]) }
        root.addChild(e)
    }

    private func disc() async {
        await add(PLWMeshBuilder.revolve([SIMD2(0, 0), SIMD2(Self.r, 0)], from: 0, to: 360, metres: Self.strokeMetres), "plw.hub.disc",
                  rgb: SIMD3<Float>(0.30, 0.64, 0.50), textured: true)
    }

    /// The moat: a bed that ramps down and up (he wades out, no lip), a water sheet over it, and the causeway filling the south crossing.
    private func moat() async {
        let c0 = 180 + Self.causewayHalf, c1 = 180 - Self.causewayHalf + 360
        await add(PLWMeshBuilder.revolve([SIMD2(Self.r, 0), SIMD2(Self.r + 2, -1.1), SIMD2(Self.mo - 2, -1.1), SIMD2(Self.mo, 0)], from: c0, to: c1, metres: 6), "plw.hub.moatbed",
                  rgb: SIMD3<Float>(0.20, 0.36, 0.34), fixed: true)
        await add(PLWMeshBuilder.revolve([SIMD2(Self.r, -0.3), SIMD2(Self.mo, -0.3)], from: c0, to: c1, metres: 6), "plw.hub.water",
                  rgb: SIMD3<Float>(0.13, 0.70, 0.83), rough: 0.08, metal: 0.1, glow: 0.12, opacity: 0.82, fixed: true, collide: false)
        await add(PLWMeshBuilder.revolve([SIMD2(Self.r, 0), SIMD2(Self.mo, 0)], from: 180 - Self.causewayHalf, to: c0, metres: 6), "plw.hub.causeway",
                  rgb: SIMD3<Float>(0.39, 0.64, 0.54), fixed: true)
    }

    /// The inner ridge, 366 to 390: solid land all round except the entrance gap (165 to 195) and the eleven door openings, each with a lintel over it.
    private func innerRidge() async {
        let (r0, r1, h) = (PLWRing.moatOuter, PLWRing.ridgeOuter, Self.innerRidgeHeight)
        let stone = SIMD3<Float>(0.52, 0.48, 0.42)
        let pageDoors = (1...11).map { p -> Float in let t = PLWRing.centerAngle(page: p); return t < 195 ? t + 360 : t }
        let doors = (pageDoors + [540]).sorted()     // 540: the south door, to the city
        var start: Float = 195
        let hw = Self.doorHalfAngle
        for d in doors {
            await add(PLWMeshBuilder.revolve([SIMD2(r0, 0), SIMD2(r0, h), SIMD2(r1, h), SIMD2(r1, 0)], from: start, to: d - hw, metres: 6), "plw.hub.ridge.\(Int(d))", rgb: stone, fixed: true)
            let top = PLWPassage.wall + PLWPassage.width / 2 + 0.7
            await add(PLWMeshBuilder.revolve([SIMD2(r0, top), SIMD2(r0, h), SIMD2(r1, h), SIMD2(r1, top), SIMD2(r0, top)], from: d - hw, to: d + hw, metres: 6), "plw.hub.lintel.\(Int(d))", rgb: stone, fixed: true)
            start = d + hw
        }
        await add(PLWMeshBuilder.revolve([SIMD2(r0, 0), SIMD2(r0, h), SIMD2(r1, h), SIMD2(r1, 0)], from: start, to: 555, metres: 6), "plw.hub.ridge.last", rgb: stone, fixed: true)
    }

    /// One page-coloured spoke from the plaza to each door's mouth, and a brighter mat where it meets the tunnel: the door ends in the hub on its colour.
    private func spokesAndMats() {
        for p in 1...11 {
            let th = PLWRing.centerAngle(page: p), rgb = PLWMath.rgb(PLWRing.pageHex[p - 1])
            let holder = Entity(); holder.name = "plw.hub.spoke.\(p)"
            let a: Float = 8, b = Self.r - 2, mid = (a + b) / 2               // from past the pedestal to the disc's edge
            holder.position = PLWMath.world(mid, th, y: 0.03)
            holder.orientation = PLWMath.rot(-th * .pi / 180)
            let spoke = tints.make(MeshResource.generateBox(size: SIMD3<Float>(2.2, 0.04, b - a)), rgb: rgb, rough: 0.7, glow: 0.3, name: "plw.hub.spokebar.\(p)")
            let mat = tints.make(MeshResource.generateBox(size: SIMD3<Float>(5, 0.05, 8)), rgb: rgb, rough: 0.6, glow: 0.55, name: "plw.hub.mat.\(p)")
            mat.position = SIMD3<Float>(0, 0.01, -(b - 4 - mid))               // local z points inward, so the outer end is -z; the mat ends at the disc's edge
            holder.addChild(spoke); holder.addChild(mat)
            root.addChild(holder); spokes[p] = holder
        }
    }

    /// The Heart: a gold pedestal and his heart1 model (about 6 m, turning), with one warm light. If the model is missing the pedestal still stands.
    private func plaza() async {
        await add(PLWMeshBuilder.revolve([SIMD2(0, 0.9), SIMD2(3.3, 0.9), SIMD2(3.6, 0.55), SIMD2(3.9, 0)], from: 0, to: 360, stepDeg: 6, metres: 2), "plw.hub.pedestal",
                  rgb: SIMD3<Float>(0.85, 0.65, 0.18), rough: 0.3, metal: 0.85, fixed: true)
        let holder = Entity(); holder.name = "plw.hub.heart"; holder.position = SIMD3<Float>(0, 0.9, 0)
        if let url = await ModelStore.fetch("heart1"), let e = await PLWLog.entity(contentsOf: url) {
            var gold = PhysicallyBasedMaterial()
            gold.baseColor = .init(tint: UIColor(red: 0.91, green: 0.70, blue: 0.10, alpha: 1))
            gold.roughness = .init(floatLiteral: 0.28); gold.metallic = .init(floatLiteral: 1)
            ThreeDModels.paint(e, gold)
            holder.addChild(ThreeDModels.fitted(e, longest: 6))
            let pivot = Entity(); pivot.position = SIMD3<Float>(0, 2.6, 0)     // the turn is about the model's own middle
            pivot.addChild(holder); holder.position = SIMD3<Float>(0, -3, 0)
            heart = pivot
            let top = Entity(); top.position = SIMD3<Float>(0, 0.9, 0); top.addChild(pivot); root.addChild(top)
        }
        let lamp = Entity(); lamp.position = SIMD3<Float>(0, 5, 0)
        lamp.components.set(PointLightComponent(color: UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1), intensity: 60000, attenuationRadius: 28))
        root.addChild(lamp)
        root.addChild(WorldLight.directional(2400, from: SIMD3<Float>(30, 50, 40), look: .zero))
    }

    /// Each door: a deck over the moat to its tunnel, and the page's number over it.
    private func doors() {
        for p in 1...11 {
            let th = PLWRing.centerAngle(page: p), rgb = PLWMath.rgb(PLWRing.pageHex[p - 1]), size = SIMD3<Float>(5, 0.3, Self.mo - Self.r + 3)
            let deck = tints.make(MeshResource.generateBox(size: size), rgb: rgb, rough: 0.8, glow: 0.2, name: "plw.hub.deck.\(p)")
            deck.position = PLWMath.world((Self.r + Self.mo) / 2, th, y: -0.13); deck.orientation = PLWMath.rot(-th * .pi / 180)
            PLWSolid.make(deck, shapes: [ShapeResource.generateBox(size: size)]); root.addChild(deck)
            let word = ModelEntity(mesh: .generateText("\(p)", extrusionDepth: 0.15, font: .systemFont(ofSize: 1.8, weight: .bold)), materials: [UnlitMaterial(color: ThreeDHouse.gold)])
            word.position = -word.visualBounds(relativeTo: nil).center
            let sign = Entity(); sign.position = PLWMath.world(Self.mo - 0.6, th, y: 6.2); sign.orientation = PLWMath.rot(PLWMath.yaw(facing: PLWMath.world(1, th)))
            sign.addChild(word); root.addChild(sign)
        }
    }

    /// Twelve pieces from his archive set into the ridge between the doors. They arrive after the room does; offline, the spots stay bare.
    private func gallery() {
        Task { @MainActor [weak self] in
            await WorldArchive.shared.load(model: AppModel.shared)
            let all = WorldArchive.shared.pieces
            guard all.count >= 12 else { return }
            for k in 0..<12 {
                guard let url = all[k * all.count / 12].thumbURL, let tex = await WorldTextures.load(url) else { continue }
                guard let self, self.loaded else { return }
                let th = Float(195 + 30 * k), fit = min(6 / Float(max(1, tex.width)), 4 / Float(max(1, tex.height)))
                let w = Float(tex.width) * fit, h = Float(tex.height) * fit
                let stand = Entity(); stand.position = PLWMath.world(PLWRing.moatOuter - 0.2, th, y: h / 2 + 1.6); stand.orientation = PLWMath.rot(PLWMath.yaw(facing: PLWMath.world(1, th)))
                var m = UnlitMaterial(); m.color = .init(tint: .white, texture: .init(tex))
                stand.addChild(ModelEntity(mesh: .generatePlane(width: w, height: h), materials: [m])); self.root.addChild(stand)
            }
        }
    }
}
