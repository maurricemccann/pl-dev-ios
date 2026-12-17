import RealityKit
import UIKit

/// The hero in the world: his GlyphGuy v4 (the world USDZ, never redrawn) or GlyphGirl (derived from it by the `buildHer` recipe, same rig, same clips).
/// The clip pack in `Models/Clips` is retargeted by joint names, so both heroes play the same animations. Feet sit on y = 0 of `root`.
@MainActor final class PLWHeroFigure {
    enum Pose { case idle, walking, jog, run, jump, land, stop, dance }
    /// Ground speed each moving clip was made at (m/s), so the clip runs at the rate his feet need. shortcut: estimated from Mixamo's
    /// human-height moves at his 1.7 m; the feel pass (spec 1.5) measures foot slide in `shot` and corrects these.
    static let clipSpeed: [Pose: Float] = [.walking: 1.4, .jog: 3.2, .run: 5.8]
    static let once: Set<Pose> = [.jump, .land, .stop]   // played through once, never looped

    let root = Entity()
    private(set) var model: Entity?
    private var anims: [Pose: AnimationResource] = [:]
    private var fitted: [Pose: AnimationResource] = [:]   // the same clips re-fitted onto his own rig by RealityKit (played on the skinned mesh)
    private var playing: Pose?
    private var controller: AnimationPlaybackController?
    private(set) var missing = false
    private var hero: PLWHero = .glyphGuy, restWritten = false
    private var furBase: [(MeshResource, MeshResource.Contents)] = []   // each mesh as it was before the fur, so another look can take it off
    private var armature: Entity?, bind = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), checked = 0
    private let upright = Entity()   // the rig correction lives here: no clip animates this entity
    private var fit: Entity?
    private var skin: ModelEntity?, hipsBind = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    private var jointsBind: [simd_quatf] = []   // every joint at rest, so describe() can say whether a move is driving him
    private var airTime: Float = 0, sinceRun: Float = 9, oneShot: (pose: Pose, left: Float)?   // a landing or a stop plays through once

    /// The bundled model for a hero, or nil when the file is not in this build (GlyphGirl until her file is added).
    private static func modelName(_ hero: PLWHero) -> String { hero == .glyphGuy ? "glyphguy-v4-world" : "glyphgirl-v4-world" }
    static func available(_ hero: PLWHero) -> Bool { ModelStore.known(modelName(hero)) }

    /// Loads the model, scaled to `height` metres (his GlyphGuy is fitted by its longest side, as the labs do), and the three clips the runtime needs.
    static let moves: [(Pose, String)] = [(.idle, "idle"), (.walking, "walking"), (.jog, "jogging"), (.run, "running"), (.jump, "jump"), (.land, "landing"), (.stop, "run-stop")]
    /// His ask 12-16: on a page the hero wears the colour of the book's character (`PLWRing.pageHex`, set by the runtime on entering), and gold stays only on his crown,
    /// which shows once the game is finished. Only the gold look gives way to this; any other look he picked is worn as it is.
    var pageHex: UInt32?, finished = false

    func wear(_ l: PLWHeroLook) {
        guard let model else { return }
        if !furBase.isEmpty {   // the fur is extra parts in his mesh: take them off before any look is painted
            for (mesh, was) in furBase { do { try mesh.replace(with: was) } catch { PLWLog.fail("fur off", error) } }
            furBase = []; restWritten = false
        }
        if l.needsRest, !restWritten { restWritten = true; writeRest(model) }
        ThreeDModels.paint(model, l.material(hero))
        if l == .fuzzy { growFur(model) }
        guard l == .gold, let hex = pageHex else { return }
        var skin = PhysicallyBasedMaterial(); skin.baseColor = .init(tint: UIColor.world(hex)); skin.roughness = .init(floatLiteral: 0.55); skin.metallic = .init(floatLiteral: 0)
        ThreeDModels.paint(model, skin)
        func crowns(_ e: Entity) -> [Entity] { (e.name.contains("path11") ? [e] : []) + e.children.flatMap(crowns) }
        for c in crowns(model) { ThreeDModels.paint(c, ThreeDModels.goldMaterial()); c.isEnabled = finished }
    }

    /// Fuzzy's fur, as glyph-look.js grows it: every skinned part is copied `PLWHeroLook.furShells` times into the same mesh, each copy
    /// pushed further out along its normal, and `plwFur` cuts each copy down to strands. One mesh, so one skeleton moves it all.
    /// The crown ("path11") and any unskinned part stay bare. shortcut: no drooping tips, add them if the fur reads stiff on his phone.
    private func growFur(_ e: Entity) {
        var hosts: [Entity] = []
        func gather(_ x: Entity) { if x.components[ModelComponent.self] != nil { hosts.append(x) }; x.children.forEach(gather) }
        gather(e)
        let tall = hosts.compactMap { $0.components[ModelComponent.self]?.mesh.bounds.extents.y }.max() ?? 0
        let n = PLWHeroLook.furShells
        let coats = (1...n).compactMap { PLWHeroLook.fur(Float($0) / Float(n), hero) }
        guard tall > 0, coats.count == n else { PLWLog.note("FAILED fur: \(tall > 0 ? "its shader could not be made" : "the hero has no mesh to measure")"); return }
        let reach = 0.022 * tall
        var grown = 0, points = 0
        for host in hosts where !host.name.contains("path11") {
            guard var mc = host.components[ModelComponent.self] else { continue }
            let was = mc.mesh.contents, first = mc.materials.count
            var c = was, added = 0
            c.models = MeshModelCollection(was.models.map { model in
                var m = model
                var parts = Array(model.parts)
                for part in model.parts {
                    let pos = part.positions.elements
                    guard part.jointInfluences != nil, let nor = part.normals?.elements, nor.count == pos.count else { continue }
                    for k in 1...n {
                        var s = MeshResource.Part(id: "\(part.id)-fur\(k)", materialIndex: first + k - 1)
                        let out = reach * Float(k) / Float(n)
                        s.positions = MeshBuffers.Positions(zip(pos, nor).map { $0 + simd_normalize($1) * out })
                        s.normals = part.normals
                        s.textureCoordinates = MeshBuffers.TextureCoordinates(pos.map { SIMD2<Float>($0.x, $0.y) / tall })
                        s.triangleIndices = part.triangleIndices
                        s.jointInfluences = part.jointInfluences
                        s.skeletonID = part.skeletonID
                        parts.append(s); added += pos.count
                    }
                }
                m.parts = MeshPartCollection(parts)
                return m
            })
            guard added > 0 else { continue }
            do { try mc.mesh.replace(with: c) } catch { PLWLog.fail("fur", error); continue }
            furBase.append((mc.mesh, was))
            mc.materials += coats
            host.components.set(mc)
            grown += 1; points += added
        }
        PLWLog.note("fur grown on \(grown) of \(hosts.count) hero meshes, \(points) points added")
    }

    /// His v4 has no UVs, so a look that follows the body (kintsugi's seams) has nothing to hold on to while he moves. This writes
    /// each vertex's rest position, over the tallest part's height, into uv0. Done only when such a look is first worn, so a phone
    /// that refuses the rewrite keeps every other look untouched.
    private func writeRest(_ e: Entity) {
        var meshes: [MeshResource] = []
        func gather(_ x: Entity) { if let m = x.components[ModelComponent.self]?.mesh { meshes.append(m) }; x.children.forEach(gather) }
        gather(e)
        let tall = meshes.map { $0.bounds.extents.y }.max() ?? 0
        guard tall > 0 else { PLWLog.note("FAILED rest pose: the hero has no mesh to measure"); return }
        var done = 0
        for mesh in meshes {
            var c = mesh.contents
            c.models = MeshModelCollection(c.models.map { model in
                var m = model
                m.parts = MeshPartCollection(model.parts.map { part in
                    var p = part
                    p.textureCoordinates = MeshBuffers.TextureCoordinates(part.positions.elements.map { SIMD2<Float>($0.x, $0.y) / tall })
                    return p
                })
                return m
            })
            do { try mesh.replace(with: c); done += 1 } catch { PLWLog.fail("rest pose", error) }
        }
        PLWLog.note("rest pose written into \(done) of \(meshes.count) hero meshes")
    }

    func load(_ hero: PLWHero, height: Float, clips: [(Pose, String)] = PLWHeroFigure.moves) async {
        self.hero = hero
        guard let url = await ModelStore.fetch(Self.modelName(hero)) else { PLWLog.note("FAILED hero model: \(hero) is not on the phone and could not be downloaded"); missing = true; return }
        guard let e = await PLWLog.entity(contentsOf: url) else { missing = true; return }
        let fit = ThreeDModels.fitted(e, longest: height)
        root.addChild(upright); upright.addChild(fit); self.fit = fit
        ThreeDModels.paint(e, ThreeDModels.goldMaterial())   // the house gold, as his GlyphGuy room shows him (the file's own colour reads grey)
        model = e
        armature = e.findEntity(named: "Armature"); bind = armature?.orientation(relativeTo: fit) ?? bind
        skin = Self.firstSkinned(e); hipsBind = skin?.jointTransforms.first?.rotation ?? hipsBind
        jointsBind = skin?.jointTransforms.map(\.rotation) ?? []
        await learn(clips.prefix(1), model: e)
        play(.idle)
        Task { [weak self] in await self?.learn(clips.dropFirst(), model: e) }   // the other moves arrive while the first place loads (they held the start up about 5 s)
    }

    private func learn(_ clips: ArraySlice<(Pose, String)>, model e: Entity) async {
        for (pose, name) in clips {
            if let u = await ModelStore.fetch("clip-\(name)"), let ce = await PLWLog.entity(contentsOf: u), let a = ce.availableAnimations.first {
                anims[pose] = a
                if let r = retarget(a, from: ce, name, model: e) { fitted[pose] = r }
            }
        }
        PLWLog.note("hero moves: \(fitted.count) of \(anims.count) re-fitted onto his rig by RealityKit\(fitted.count == anims.count ? "" : "; the rest play with the holder correction")")
    }

    /// The clip for this frame: in the air the jump; touching down after 0.35 s of air, the landing; stopping within 0.5 s of a run,
    /// the run-to-stop; otherwise idle, walk, jog or run by ground speed (a missing jog or run clip falls back to walk). A landing or stop
    /// plays through once, and gives way the moment he moves off at walking pace or faster.
    func pose(grounded: Bool, speed: Float, dt: Float) -> Pose {
        if !grounded { airTime += dt; oneShot = nil; return .jump }
        sinceRun = speed >= 4.5 ? 0 : sinceRun + dt
        if airTime > 0.35, let d = anims[.land]?.definition.duration { oneShot = (.land, Float(d)) }
        else if oneShot == nil, playing == .run || playing == .jog, speed < 1, sinceRun < 0.5, let d = anims[.stop]?.definition.duration { oneShot = (.stop, Float(d)) }
        airTime = 0
        if let o = oneShot {
            if o.left > dt, speed < 2.4 { oneShot = (o.pose, o.left - dt); return o.pose }
            oneShot = nil
        }
        let want: Pose = speed < 0.4 ? .idle : speed < 2.4 ? .walking : speed < 6.5 ? .jog : .run
        return anims[want] != nil ? want : (speed < 0.4 ? .idle : .walking)
    }

    /// Switches the clip (the engine blends over 0.2 s) and keeps a moving clip's rate matched to his ground speed.
    func play(_ p: Pose, speed: Float = 0) {
        if p == playing {
            if let c = controller, let base = Self.clipSpeed[p] { c.speed = min(1.8, max(0.7, speed / base)) }
            return
        }
        guard let model, let a = anims[p] else { return }
        playing = p
        if let r = fitted[p], let skin {     // Apple's retargeting: joints only, so nothing tips the rig over
            controller = skin.playAnimation(Self.once.contains(p) ? r : r.repeat(), transitionDuration: 0.2, startsPaused: false)
        } else {
            controller = model.playAnimation(Self.once.contains(p) ? a : a.repeat(), transitionDuration: 0.2, startsPaused: false)
        }
        if let base = Self.clipSpeed[p] { controller?.speed = min(1.8, max(0.7, speed / base)) }
    }

    /// S350 (his "facing down like a stiff board"): the clip files' rig is turned 90 degrees from the model's (measured in Blender:
    /// the model's Armature prim carries +90 deg X, every clip's carries none). If a clip drives that prim (or the model above it), counter-rotate a holder no clip touches
    /// so his rig keeps its bind orientation. Called every frame; logs once what it found, so his device log settles the cause.
    func hold() {
        guard let fit, let arm = armature else { return }
        let now = arm.orientation(relativeTo: fit)          // whatever the clip did to the rig and everything above it inside the model
        let r = bind * now.inverse, pivot = arm.position(relativeTo: fit)
        upright.orientation = r
        upright.position = pivot - r.act(pivot)              // turn about the rig's own origin, not the feet
        checked += 1
        if checked == 60 {
            let off = 2 * acos(min(1, abs(simd_dot(bind.vector, now.vector)))) * 180 / .pi
            let up = arm.convert(direction: [0, 1, 0], to: root)
            let hips = skin?.jointTransforms.first?.rotation ?? hipsBind
            let hipOff = 2 * acos(min(1, abs(simd_dot(hipsBind.vector, hips.vector)))) * 180 / .pi
            PLWLog.note("hero hips (\(skin?.jointNames.first ?? "none")): clip turns them \(Int(hipOff)) deg from bind")
            PLWLog.note("hero rig v2: clip turns the rig \(Int(off)) deg; after correction rig up = \(String(format: "%.2f %.2f %.2f", up.x, up.y, up.z)) (bind up = \(String(format: "%.2f %.2f %.2f", bind.act([0, 1, 0]).x, bind.act([0, 1, 0]).y, bind.act([0, 1, 0]).z)))")
        }
    }

    /// Apple's own fix for a clip made on a rig that faces another way (RealityKit `RetargetingConfiguration.automatchBiped`, whose two
    /// root transforms exist "when characters are positioned or oriented differently in their bind poses"). Nil, with a log line, when
    /// anything is missing; the clip then plays as before under the holder correction in `hold()`.
    private func retarget(_ a: AnimationResource, from ce: Entity, _ name: String, model e: Entity) -> AnimationResource? {
        guard #available(iOS 27.0, *) else { return nil }   // shortcut: assumed iOS 27 SDK API; older iOS keeps the holder correction
        guard let srcSkin = Self.firstSkinned(ce), let src = srcSkin.model?.mesh.contents.skeletons.first,
              let dst = skin?.model?.mesh.contents.skeletons.first else { PLWLog.note("hero retarget \(name): no skeleton in the clip or the model"); return nil }
        let def = a.definition
        let sampled = (def as? SampledAnimation<JointTransforms>)
            ?? (def as? AnimationGroup)?.group.compactMap { $0 as? SampledAnimation<JointTransforms> }.first
        guard let sampled else { PLWLog.note("hero retarget \(name): clip is \(type(of: def)), not sampled joints"); return nil }
        do {
            let srcRot = ce.findEntity(named: "Armature")?.orientation(relativeTo: ce) ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let dstRot = e.findEntity(named: "Armature")?.orientation(relativeTo: e) ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let cfg = try RetargetingConfiguration.automatchBiped(try SkeletonResource(from: src), sourceTransform: Transform(rotation: srcRot),
                                                                   to: try SkeletonResource(from: dst), targetTransform: Transform(rotation: dstRot))
            return try AnimationResource.generate(with: try sampled.processAndCreateAnimation(retargeting: cfg))
        } catch { PLWLog.fail("hero retarget \(name)", error); return nil }
    }

    private static func firstSkinned(_ e: Entity) -> ModelEntity? {
        if let m = e as? ModelEntity, !m.jointNames.isEmpty { return m }
        for c in e.children { if let m = firstSkinned(c) { return m } }
        return nil
    }

    /// One line for a session (PLWEyes "hero"): what plays, how many clips loaded and were re-fitted, how far the rig and hips sit from bind.
    func describe() -> String {
        func deg(_ a: simd_quatf, _ b: simd_quatf) -> Int { Int(2 * acos(min(1, abs(simd_dot(a.vector, b.vector)))) * 180 / .pi) }
        let now = fit.flatMap { armature?.orientation(relativeTo: $0) } ?? bind
        let hips = skin?.jointTransforms.first?.rotation ?? hipsBind
        // pose: the sum over all joints of degrees from rest; equal at every picture of a screen = he is frozen (12-16, the tour's motion test)
        var pose: Float = 0
        for (rest, cur) in zip(jointsBind, skin?.jointTransforms.map(\.rotation) ?? []) {
            let d: Float = min(1, abs(simd_dot(rest.vector, cur.vector)))
            pose += 2 * acos(d) * 180 / Float.pi
        }
        return "hero \(model == nil ? "MISSING" : "loaded"), playing \(playing.map { "\($0)" } ?? "nothing"), clips \(anims.count), re-fitted \(fitted.count), joints \(skin?.jointNames.count ?? 0), rig off bind \(deg(bind, now)) deg, hips off bind \(deg(hipsBind, hips)) deg, upright holder \(deg(upright.orientation, simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))) deg, pose \(String(format: "%.1f", pose)) deg, rate \(controller?.speed ?? 0), visible \(root.isEnabled)"
    }

    func setVisible(_ on: Bool) { root.isEnabled = on }
}
