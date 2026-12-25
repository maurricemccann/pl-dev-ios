import SwiftUI
import RealityKit
import UIKit
import simd

/// The integrator: the one place that drives a room. It owns the engine view's frame, the character controller (gravity, double jump, the orb),
/// the camera rig, the triggers, the glyph keys, the save and the palette. A room never touches any of these; it answers `step` and `receive`
/// with commands, and this validates and applies each one (idempotently). One area is loaded at a time (S366): a room at the origin with its tunnels
/// (PLWPassage), and walking into a tunnel fades to a chapter card, loads the place it leads to and sets him down there.
@MainActor @Observable final class PLWRuntime {
    // what the screen watches
    private(set) var ready = false
    private(set) var loadFailed = false
    private(set) var caption: String?
    private(set) var fps = 0
    private(set) var frameMS: Float = 0
    private(set) var worstMS: Float = 0
    private(set) var readout = ""
    private(set) var notice: String?                              // one plain line when a room fell back to the greybox
    private(set) var card: PLWArea?                               // the chapter card showing while a place loads
    private(set) var ending = false                               // the card after the Embrace
    private(set) var kept: PLWGlyph?                              // the glyph just kept: the card on screen for a moment
    private(set) var found = 0                                    // bumps on every glyph, so the count on screen redraws
    private(set) var hint = ""                                    // what to do now
    private(set) var botReport = ""
    private(set) var lives = PLWLives()                         // lives in an area that plays with them (page 1 so far); redrawn as hearts
    private(set) var paused = false
    private(set) var canThrow = false                             // the THROW button shows
    private(set) var look: PLWHeroLook = .gold
    @ObservationIgnored private var skipped = false
    func skipEnding() { skipped = true }
    func wear(_ l: PLWHeroLook) { look = l; figure.wear(l); store.commit { $0.look = l.rawValue } }
    func pause() { paused = true; input.reset(); sound.hush(true) }

    /// A short burst of house gold where he stands when a glyph is kept (the same sparks the practice pack uses).
    private func goldBurst(at p: SIMD3<Float> = [0, 0.4, 0], in parent: Entity? = nil, count: Int = 120) {
        let e = Entity()
        var s = ParticleEmitterComponent.Presets.sparks
        s.mainEmitter.color = .constant(.single(UIColor(red: 1, green: 0.85, blue: 0.45, alpha: 1)))
        s.emitterShapeSize = [0.5, 0.05, 0.5]
        s.burstCount = count; s.isEmitting = false
        e.components.set(s); e.position = p; (parent ?? player).addChild(e)
        e.components[ParticleEmitterComponent.self]?.burst()
        Task { @MainActor [weak e] in try? await Task.sleep(for: .seconds(3)); e?.removeFromParent() }
    }
    func resume() { paused = false; sound.enter(current); sound.hush(false) }
    @ObservationIgnored private let sound = PLWSound()
    @ObservationIgnored private var dreamRing = ModelEntity()

    let engine = WorldEngine(fov: 62, far: 1400)
    let input = PLWInput()
    let store: PLWSaveStore
    let tuning = PLWTuning.shared
    private let camera = PLWCameraRig()
    private let figure = PLWHeroFigure()
    private let player = Entity()           // the capsule's centre
    private let visual = Entity()           // feet at the capsule's base; turns to face where he goes
    private let ball = ModelEntity()
    private let dreamOrb = ModelEntity()
    private let carry = Entity()             // what he carries: hidden whenever he is
    private let thrower = PLWThrower()       // the dream in the air
    private let wheel = Entity()             // what he rides, under his feet
    private let crown = Entity()             // loops of his curve over the head, page 1 until the Hiding
    @ObservationIgnored private let stage = Entity()                             // the one loaded room and its tunnels
    @ObservationIgnored private var room: (any PLWRoom)?
    @ObservationIgnored private var passages: [PLWPassage] = []
    @ObservationIgnored private var tints = PLWTintBook()
    @ObservationIgnored private var way = PLWWay([])
    @ObservationIgnored private var sideWay: (id: String, way: PLWWay)?
    @ObservationIgnored private var botBack: PLWWay?                           // the bot's way home from a side mission
    @ObservationIgnored private var botBackEnd = SIMD3<Float>.zero
    @ObservationIgnored private var botSide: [SIMD3<Float>]?       // the walk to the side mission the light is on
    @ObservationIgnored private var tableSeen = false                          // room 5's goal has two steps
    @ObservationIgnored private let guide = ModelEntity()
    @ObservationIgnored private let beacon = ModelEntity()   // a thin column of gold light standing on the goal, so the way on can be seen from across the room (the reference's lit doorways)
    @ObservationIgnored private let sky = ModelEntity()
    @ObservationIgnored private var travelling = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private let eyes = PLWEyes()                            // a session's eyes while Debug is on (PLWEyes)
    private(set) var current: PLWArea = .p1
    @ObservationIgnored private var active: Set<String> = []    // triggers the player stands in

    @ObservationIgnored private var vel = SIMD3<Float>.zero
    @ObservationIgnored private var jumpsUsed = 0
    @ObservationIgnored private var coyote: Float = 0
    @ObservationIgnored private var jumpBuffer: Float = 0
    @ObservationIgnored private var jumpRising = false              // a jump he made is still going up; letting go cuts it short
    @ObservationIgnored private var airLock: Float = 0
    @ObservationIgnored private var wasGrounded = true
    @ObservationIgnored private var hitTimes: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var stillAtGoal: Float = 0
    @ObservationIgnored private var lastHit = ""            // step 1.7: the last solid thing he touched, so each new one is logged once
    @ObservationIgnored private var coasting: Float = 0      // seconds he has kept moving with the stick let go
    @ObservationIgnored private var facing: Float = 0
    @ObservationIgnored private var lookIdle: Float = 9                   // seconds since the right thumb last turned the view
    @ObservationIgnored private var clock: Float = 0
    @ObservationIgnored private var jumpTimes: [Float] = []
    @ObservationIgnored private var asBall = false
    @ObservationIgnored private var dreamRise: Float = 0
    @ObservationIgnored private var captionUntil: Float = 0
    @ObservationIgnored private var statTime: Float = 0
    @ObservationIgnored private var statFrames = 0
    @ObservationIgnored private var statWorst: Float = 0
    @ObservationIgnored private var started = false
    @ObservationIgnored private var heldPose: String?                           // "curl" until a room says "stand"
    @ObservationIgnored private var orbOverride: Bool?                          // a room that draws its own pearl hides ours
    @ObservationIgnored private var lunge: Float = 0                            // his body leans into the throw, then back
    @ObservationIgnored private var lastThrow: Float = 0
    @ObservationIgnored private var ride: PLWRide?
    @ObservationIgnored private var rideYaw: Float = 0, rideSpeed: Float = 0, rideTip: Float = 0, rideLean: Float = 0, rideRoll: Float = 0
    @ObservationIgnored private var rammed: [String: Float] = [:]
    @ObservationIgnored private var pendingLift: Float = 0                      // updraft acceleration a room asked for, used on the next frame
    @ObservationIgnored private var railPoints: [SIMD3<Float>] = []             // room-local zip path; empty = not on a rail
    @ObservationIgnored private var railIndex = 0
    @ObservationIgnored private var railSpeed: Float = 0
    @ObservationIgnored private var railClock: Float = 0                        // seconds on this rail; a ride that never arrives is let go
    private let softKick = UIImpactFeedbackGenerator(style: .soft)
    private let lightKick = UIImpactFeedbackGenerator(style: .light)
    /// glTF models face +Z. If a hero is seen walking backwards on device, this one value (set to .pi) fixes it.
    private let facingOffset: Float = 0

    /// `quiet`: no captions or hints (screenshots). `bot`: the game plays itself, page by page, and reports (PLWBot).
    let quiet: Bool
    @ObservationIgnored private var bot: PLWBot?
    @ObservationIgnored private var feel: PLWFeel?     // the feel probe (S367): scripted inputs, measured numbers in Documents/plw-feel.txt
    init(store: PLWSaveStore, quiet: Bool = false, bot: Bool = false, feel: Bool = false) { self.store = store; self.quiet = quiet; self.bot = bot ? PLWBot() : nil; self.feel = feel ? PLWFeel() : nil; card = store.save.checkpointArea; current = store.save.checkpointArea }

    // MARK: start, enter, stop

    func start() async {
        guard !started else { return }
        started = true
        PLWLog.trace("runtime start")
        let t = tuning
        player.name = "plw.player"
        player.components.set(CharacterControllerComponent(radius: t.capsuleRadius, height: t.capsuleHeight,
                                                           slopeLimit: t.slopeLimitDegrees * .pi / 180, stepLimit: t.stepLimit))
        visual.position.y = -t.capsuleHeight / 2
        player.addChild(visual)
        await figure.load(store.save.hero, height: t.capsuleHeight)
        PLWLog.trace("hero loaded missing=\(figure.missing)")
        if figure.missing {
            AppModel.shared.debug.note("plworld", "hero model missing; stand-in shown")
            let skin = SimpleMaterial(color: .systemYellow, roughness: 0.6, isMetallic: false)
            let body = ModelEntity(mesh: .generateCylinder(height: 1.3, radius: 0.28), materials: [skin]); body.position.y = 0.65
            let head = ModelEntity(mesh: .generateSphere(radius: 0.22), materials: [skin]); head.position.y = 1.5
            figure.root.addChild(body); figure.root.addChild(head)
        }
        look = PLWHeroLook.of(store.save); figure.wear(look)
        visual.addChild(figure.root)
        let dreamSkin = await PLWDreamLook.material()
        ball.model = ModelComponent(mesh: .generateSphere(radius: 0.55), materials: [dreamSkin])
        ball.position.y = 0.55; ball.isEnabled = false
        visual.addChild(ball)
        dreamOrb.model = ModelComponent(mesh: .generateSphere(radius: 0.22), materials: [dreamSkin])
        dreamOrb.isEnabled = false
        visual.addChild(carry); carry.addChild(dreamOrb)                                        // in his hands, in front of him (his word: carried, not floating)
        dreamRing = await PLWDreamLook.ring(); dreamOrb.addChild(dreamRing)
        await thrower.build(skin: dreamSkin); engine.add(thrower.root)
        wheel.isEnabled = false; visual.addChild(wheel)
        for k in 0..<3 {
            let r = 0.24 + Float(k) * 0.07, pts = (0...48).map { i -> SIMD3<Float> in
                let a = Float(i) / 48 * 2 * Float.pi
                return SIMD3<Float>(cos(a) * r, sin(a * Float(2 + k)) * 0.06, sin(a) * r)
            }
            let loop = ModelEntity(mesh: await PLWD.tube(pts, radius: { _ in 0.014 }, sides: 6), materials: [ThreeDModels.goldMaterial()])
            loop.position.y = Float(k) * 0.07; crown.addChild(loop)
        }
        crown.position.y = 2.0; crown.isEnabled = false; carry.addChild(crown)
        engine.add(player)
        engine.add(stage)
        guide.model = ModelComponent(mesh: .generateSphere(radius: 0.13), materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.86, blue: 0.4, alpha: 1))])
        let glow = Entity(); glow.components.set(PointLightComponent(color: UIColor(red: 1, green: 0.82, blue: 0.4, alpha: 1), intensity: 6000, attenuationRadius: 5)); guide.addChild(glow)
        engine.add(guide)
        var column = UnlitMaterial(color: UIColor(red: 1, green: 0.86, blue: 0.4, alpha: 1)); column.blending = .transparent(opacity: .init(floatLiteral: 0.2))
        beacon.model = ModelComponent(mesh: .generateCylinder(height: 40, radius: 0.3), materials: [column]); beacon.isEnabled = false
        engine.add(beacon)
        tints.tile = await PLWTintBook.loadTile()
        sky.model = ModelComponent(mesh: .generateSphere(radius: 600), materials: []); sky.isEnabled = tints.tile != nil     // his tile is the sky
        engine.add(sky)
        engine.onFrame = { [weak self] dt in self?.frames += 1; self?.frame(dt) }
        if let bot { watch(bot) }
        await arrive(store.save.checkpointArea, port: store.save.checkpointPort)
        eyes.start(engine: engine) { [weak self] cmd, arg in await self?.inspect(cmd, arg) ?? (false, "gone") }
    }

    /// The bot's heartbeat: a line every 20 s whether or not frames run, so a frozen view shows in its report.
    private func watch(_ b: PLWBot) {
        Task { [weak self] in
            while let self, !self.stopped, self.bot === b { b.beat(frames: self.frames, ready: self.ready); try? await Task.sleep(for: .seconds(20)) }
        }
    }

    func stop() {
        engine.onFrame = { _ in }
        eyes.stop()
        sound.stop()
        stopped = true
        clear()
        store.flush()
    }

    /// Stands the hero on `port` of `area`, loading it first if it is not the one loaded, and applies the look.
    func enter(_ area: PLWArea, port: String) async {
        ready = false
        lives = PLWLives(); botSide = nil; botBack = nil      // the bot's walk to a side mission belongs to the area it was made in
        railPoints = []; pendingLift = 0; heldPose = nil; orbOverride = nil; camera.lean = nil; dreamRise = 0; active = []; vel = .zero
        thrower.reset(); stepOff(); vel = .zero; rammed = [:]; lunge = 0
        if room?.id != area {
            clear()
            await build(area)
            guard !stopped else { clear(); return }
            guard room != nil else { loadFailed = true; return }
        }
        loadFailed = false
        current = area
        let spot = room?.ports[port] != nil ? port : "start"
        store.commit { $0.reached.insert(area); $0.checkpointArea = area; $0.checkpointPort = spot }
        applyLook()
        figure.pageHex = area.page == nil ? nil : area.hex; figure.finished = store.save.completed.contains(.p11); figure.wear(look)   // the page's colour on the hero
        sound.enter(area); sound.hush(false)
        place(at: spot)
        updateDreamOrb()
        bot?.entered(area)
        bot?.verifyKept(seeds: store.save.glyphs.filter { $0.page == area }.count, marks: store.save.marks.count)
        if let b = bot, area == .p1, let key = store.save.packKeys?.first(where: { PLWBirthPlay.packKeys.contains($0) }), let p = PLWPackSync.deal(key) { b.packOpenedOffline(key, cards: p.cards.compactMap(\.piece)) }
        ready = true
    }

    /// `enter` behind a chapter card. Every way between places comes through here (tunnels, the map, Continue).
    func travel(to area: PLWArea, port: String = "start") {
        guard !travelling else { return }
        Task { await arrive(area, port: port) }
    }

    private func arrive(_ area: PLWArea, port: String) async {
        guard !travelling, !stopped else { return }
        travelling = true; ready = false; paused = false; caption = nil; input.reset()
        ending = area == .hub && store.save.completed.contains(.p11) && !store.save.marks.contains("ended")
        if ending { store.commit { $0.marks.insert("ended") } }
        skipped = false
        card = area
        let from = ContinuousClock.now
        try? await Task.sleep(for: .milliseconds(450))                   // the card is up before the room goes
        await enter(area, port: port)
        PLWLog.note("arrived \(area) at \(port): room \(room != nil), ready \(ready), \((ContinuousClock.now - from).components.seconds) s, \(frames) frames so far")
        let least: Duration = bot != nil ? .zero : ending ? .seconds(PLWBook.endingTime) : .milliseconds(1800)
        while ContinuousClock.now - from < least, !skipped, !stopped { try? await Task.sleep(for: .milliseconds(100)) }
        card = nil; ending = false; travelling = false
    }

    /// Builds `area`; a room that fails to load is replaced by the greybox so there is always ground to stand on.
    private func build(_ area: PLWArea) async {
        var r: any PLWRoom = PLWRoomRegistry.make(area)
        do { try await r.load() } catch {
            PLWLog.fail("room \(area.rawValue) (greybox stands in)", error)
            r.unload()
            notice = "Area \(area.rawValue) did not load: \(String(describing: error)). A plain room stands in. Settings > Log has the details."
            r = PLWRoomGreybox(area: area)
            do { try await r.load() } catch { PLWLog.fail("greybox for room \(area.rawValue)", error); return }
        }
        guard !stopped else { r.unload(); return }
        r.restore(store.save)
        stage.addChild(r.root)
        solidify(r.root)
        await hangPlate(area, in: r)
        room = r
        passages = PLWJourney.passages(r)
        for p in passages { stage.addChild(p.root); p.build(from: area.hex, to: p.to.hex, tints: tints) }
        var route = r.route
        if let out = passages.last, area != .hub { route.append(out.root.convert(position: SIMD3<Float>(0, 0, -out.length), to: nil)) }
        way = PLWWay(route)
        tableSeen = false
    }

    /// His book page for the area, framed and standing beside the way in (his ask 12-17: his pictures in the world on each page, not only on the card). No collision.
    private func hangPlate(_ area: PLWArea, in r: any PLWRoom) async {
        guard let page = area.page, let url = PLWBook.plateURL(page), let tex = try? await TextureResource(contentsOf: url) else { return }
        let tr = r.ports["start"] ?? Transform(), fwd = tr.rotation.act(SIMD3<Float>(0, 0, -1)), right = SIMD3<Float>(-fwd.z, 0, fwd.x)
        let w: Float = 1.8, h = w * Float(tex.height) / Float(max(1, tex.width))
        var art = UnlitMaterial(); art.color = .init(tint: .white, texture: .init(tex))
        let holder = Entity(); holder.name = "plw.plate"
        holder.position = tr.translation + fwd * 5 + right * 2.4 + SIMD3<Float>(0, 0.6 + h / 2, 0); holder.orientation = tr.rotation
        holder.addChild(ModelEntity(mesh: .generatePlane(width: w + 0.16, height: h + 0.16), materials: [UnlitMaterial(color: .black)]))
        let face = ModelEntity(mesh: .generatePlane(width: w, height: h), materials: [art]); face.position = [0, 0, 0.01]
        holder.addChild(face)
        r.root.addChild(holder)
    }

    private func clear() {
        for p in passages { p.root.removeFromParent() }
        passages = []
        room?.root.removeFromParent(); room?.unload(); room = nil
        tints = { let t = PLWTintBook(); t.tile = tints.tile; return t }()   // the old room's tunnels leave the book too
        active = []
    }

    private func place(at port: String) {
        guard let r = room else { return }
        let tr = r.ports[port] ?? r.ports["start"] ?? Transform()
        let p = r.root.convert(position: tr.translation, to: nil)
        player.teleportCharacter(to: p + SIMD3(0, tuning.capsuleHeight / 2 + 0.05, 0), relativeTo: nil)   // S350: a plain position set was undone by the controller, so a respawn looped forever (his 1:10 PM recording)
        let fwd = tr.rotation.act(SIMD3<Float>(0, 0, -1))
        camera.yaw = atan2(-fwd.x, -fwd.z); camera.snap()
        facing = camera.yaw; vel = .zero; airLock = 0.2
    }

    // MARK: building blocks

    /// The contract gives every solid piece a static collision shape; the character controller wants a static body as well, so add one.
    private func solidify(_ e: Entity) {
        if let c = e.components[CollisionComponent.self], c.mode != .trigger, !e.components.has(PhysicsBodyComponent.self) {
            e.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        }
        for k in e.children { solidify(k) }
    }

    /// Which of the room's trigger boxes he stands in, by arithmetic: collision events are not promised for a character controller.
    private func sense(_ room: any PLWRoom, at p: SIMD3<Float>) {
        for t in room.triggers {
            let d = simd_quatf(angle: -t.yaw, axis: SIMD3<Float>(0, 1, 0)).act(p - t.center), h = t.halfExtents
            let inside = abs(d.x) <= h.x && abs(d.y) <= h.y && abs(d.z) <= h.z
            guard inside != active.contains(t.id) else { continue }
            if inside { active.insert(t.id) } else { active.remove(t.id) }
            if inside, t.id == "p5.table" { tableSeen = true }
            apply(room.receive(PLWTriggerEvent(id: t.id, phase: inside ? .entered : .exited)), from: room)
        }
    }

    private func goal(_ room: any PLWRoom) -> (goal: PLWGoal, at: SIMD3<Float>)? {
        if let q = room.quest(store.save) { return (PLWGoal(trigger: q.id, hint: q.hint, reach: q.reach), q.at) }
        guard let g = PLWJourney.goal(current, store.save, tableSeen: tableSeen), let t = room.triggers.first(where: { $0.id == g.trigger }) else { return nil }
        return (g, SIMD3(t.center.x, t.center.y - min(t.halfExtents.y, 1), t.center.z))
    }

    /// The point a few metres on that leads to the goal, then to the way out; in the hub, the next page's door.
    private func sideGoal(_ room: any PLWRoom) -> (goal: PLWGoal, at: SIMD3<Float>)? {
        guard let g = PLWJourney.sideGoal(current, store.save), let t = room.triggers.first(where: { $0.id == g.trigger }) else { return nil }
        return (g, SIMD3(t.center.x, t.center.y - min(t.halfExtents.y, 1), t.center.z))
    }

    private func lead(_ room: any PLWRoom, from p: SIMD3<Float>, ahead: Float, side: Bool = true) -> SIMD3<Float> {
        if current == .hub {
            let page = (1...11).first { !store.save.completed.contains(PLWArea(rawValue: $0) ?? .p1) } ?? 1
            let d = PLWMath.world(PLWRing.moatOuter + 4, PLWRing.centerAngle(page: page)) - p, l = simd_length(d)
            return l > ahead ? p + d / l * ahead : p + d
        }
        if current.isRegion, store.save.completed.contains(current) {
            let d = SIMD3<Float>(0, 0, 4) - p, l = simd_length(d)
            return l > ahead ? p + d / l * ahead : p + d
        }
        if let q = room.quest(store.save) {
            if sideWay?.id != q.id { sideWay = (q.id, PLWWay(q.route.isEmpty ? room.route : q.route)) }
            return sideWay!.way.aim(p, goal: q.at, ahead: ahead)
        }
        if side, let s = sideGoal(room), let pts = PLWJourney.sideRoute(s.goal.trigger) {      // the bot keeps to the main route: it asks with side false
            if sideWay?.id != s.goal.trigger { sideWay = (s.goal.trigger, PLWWay(pts)) }
            return sideWay!.way.aim(p, goal: s.at, ahead: ahead)
        }
        return way.aim(p, goal: goal(room)?.at, ahead: ahead)
    }

    private func moveGuide(_ room: any PLWRoom, from p: SIMD3<Float>, dt: Float, hidden: Bool) {
        if let g = goal(room) ?? sideGoal(room), tuning.guide, !quiet, !hidden { beacon.isEnabled = true; beacon.position = g.at + SIMD3(0, 20, 0) } else { beacon.isEnabled = false }
        guide.isEnabled = tuning.guide && !quiet && !hidden
        guard guide.isEnabled else { return }
        let want = lead(room, from: p, ahead: 6) + SIMD3(0, 1.5 + 0.12 * sin(clock * 2.2), 0)
        guide.position = simd_distance(guide.position, want) > 25 ? want : guide.position + (want - guide.position) * min(1, dt * 4)
    }

    private func updateHint(_ room: any PLWRoom, at p: SIMD3<Float>) {
        let line: String
        if room.glyphs.contains(where: { !store.save.glyphs.contains($0.key) && simd_distance($0.position, p + SIMD3(0, 0.9, 0)) < 2.4 }) { line = "ACT to take the glyph." }
        else if let g = goal(room) ?? sideGoal(room) { line = g.goal.hint }
        else if current == .hub { line = store.save.completed.filter { $0.page != nil }.count >= 11 ? "All eleven pages are yours. Walk anywhere." : "Follow the light to the next door." }
        else { line = "The way on is open. Follow the light." }
        if line != hint { hint = line }
    }

    // MARK: the frame

    private func frame(_ rawDt: Float) {
        guard ready, !paused, let room else { return }
        let world = player.position
        var inTunnel = false
        for p in passages {
            guard let d = p.depth(world) else { continue }
            if d > p.length * 0.6 { travel(to: p.to, port: p.port); return }
            inTunnel = d > 0.8
        }
        let fp = inTunnel || tuning.firstPerson || active.contains { $0.hasPrefix("tunnel") }
        if fp != camera.firstPerson { camera.firstPerson = fp; figure.setVisible(!fp && !asBall) }
        let dt = min(rawDt, 0.05)                                  // a hitch never throws him through a floor
        clock += dt
        tick(rawDt)
        var s = input.sample()
        if let bot {
            let here = world - SIMD3(0, tuning.capsuleHeight / 2, 0), g = goal(room)
            let there = g.map { simd_distance(SIMD2($0.at.x, $0.at.z), SIMD2(here.x, here.z)) < $0.goal.reach } ?? false
            // after the well the bot takes the seeds the light points to (the balcony, the cellar), then walks back the way it came and on to the exit
            let side = g == nil ? sideGoal(room) : nil
            let sideThere = side.map { simd_distance(SIMD2($0.at.x, $0.at.z), SIMD2(here.x, here.z)) < $0.goal.reach && abs($0.at.y - here.y) < 1.6 } ?? false
            if let s = side, let pts = PLWJourney.sideRoute(s.goal.trigger) {
                // the canyon's missions are walked one at a time: back out of the last before the next (page 1's open cave lets the bot cut across)
                if current == .p2 { if let prev = botSide, prev.count != pts.count { botBack = PLWWay(Array(prev.reversed())); botBackEnd = prev[0] } } else { botBack = nil }
                botSide = pts
            } else if let pts = botSide {
                botSide = nil
                if current != .p1 || store.save.completed.contains(.p1) { botBack = PLWWay(Array(pts.reversed())); botBackEnd = pts[0] }   // page 1's asks come before the well and are each walked on from the last
            }
            if botBack != nil, simd_distance(SIMD2(botBackEnd.x, botBackEnd.z), SIMD2(here.x, here.z)) < 3 { botBack = nil }
            let aim = botBack != nil ? botBack!.aim(here, goal: nil, ahead: 2) : lead(room, from: here, ahead: 2, side: side != nil)
            let (move, act) = bot.play(here, toward: aim, arrived: there || sideThere, done: room.quest(store.save) == nil && store.save.completed.contains(current) && !sideThere, pit: pitAhead(from: here, toward: aim), dt: dt)
            if let yaw = move { camera.yaw = yaw; s.move = SIMD2(0, 0.78) }
            if sideThere, let p2 = room as? PLWRoomP2, let mark = p2.unlitMarks.first { let d = mark - here; camera.yaw = atan2(-d.x, -d.z) }   // the Look on the ledge: face his marks in turn
            s.actPressed = act && bot.actEdge; s.actHeld = act; s.jumpPressed = bot.jump; s.jumpHeld = bot.jumpHeld
            // at a game that wants a throw he turns to the nearest thing the dream can hit; anywhere, he throws at what the gold ring marks
            if there, let t = room.targets.min(by: { simd_distance($0.at, here) < simd_distance($1.at, here) }), simd_distance(t.at, here) < PLWThrow.range {
                let d = t.at - here; camera.yaw = atan2(-d.x, -d.z)
            }
            if thrower.aimed != nil, clock - lastThrow > 1.4 { s.throwPressed = true }
            if bot.report != botReport { botReport = bot.report }
            if let skip = bot.giveUp { travel(to: skip); return }
        }
        if let feel {
            let o = feel.step(dt: dt, speed: simd_length(SIMD2(vel.x, vel.z)), y: player.position.y, grounded: wasGrounded,
                              gap: simd_distance(engine.camera.position(relativeTo: nil), player.position))
            if o.reset { vel = .zero; place(at: "start"); camera.snap(); return }
            s.move = o.move; s.jumpPressed = o.jump; s.jumpHeld = o.held
        }
        camera.yaw += s.lookYaw; camera.pitch += s.lookPitch
        lookIdle = s.lookYaw != 0 || s.lookPitch != 0 ? 0 : lookIdle + rawDt
        let onRail = !railPoints.isEmpty
        if onRail { s.move = .zero; s.jumpPressed = false; s.actPressed = false; s.throwPressed = false }   // input is locked until the rail ends
        if ride != nil, s.actPressed { stepOff(); s.actPressed = false }

        // the orb: JUMP twice, then ACT within 1.3 s, and he rolls as the dream orb at three times the speed; the same again and he is himself
        if s.jumpPressed { jumpTimes.append(clock); if jumpTimes.count > 3 { jumpTimes.removeFirst() } }
        let nearGoal = goal(room).map { simd_length(SIMD2($0.at.x - world.x, $0.at.z - world.z)) < $0.goal.reach + 10 } ?? false   // his play 12-08: jumping at a gate, then ACT, turned him into the ball
        if s.actPressed, !nearGoal, ride == nil, jumpTimes.count >= 2, clock - jumpTimes[jumpTimes.count - 2] < 1.3 {
            jumpTimes = []; asBall.toggle(); s.actPressed = false
            ball.isEnabled = asBall; figure.setVisible(!asBall && !camera.firstPerson)
        }

        let t = tuning
        let state = player.components[CharacterControllerStateComponent.self]
        airLock = max(0, airLock - dt)
        let grounded = (state?.isOnGround ?? false) && airLock == 0
        if grounded { coyote = 0.1; jumpsUsed = 0 } else { coyote = max(0, coyote - dt) }
        if !grounded && coyote == 0 && jumpsUsed == 0 { jumpsUsed = 1 }       // walked off a ledge: the next press is the double jump
        jumpBuffer = s.jumpPressed ? 0.14 : max(0, jumpBuffer - dt)

        // horizontal: the stick relative to the camera, easing toward the wanted speed
        let raw = simd_length(s.move)
        let mag: Float = raw < 0.08 ? 0 : min(1, (raw - 0.08) / 0.7)           // a small dead zone, full walk at 78% of the stick
        let runShare = max(0, min(1, (raw - 0.85) / 0.15))
        var top = (t.walk * mag) * (1 - runShare) + t.run * runShare
        if asBall { top *= t.orbSpeedFactor }
        let fwd = SIMD3<Float>(-sin(camera.yaw), 0, -cos(camera.yaw)), right = SIMD3<Float>(cos(camera.yaw), 0, -sin(camera.yaw))
        var wish = fwd * s.move.y + right * s.move.x
        if simd_length_squared(wish) > 1e-6 { wish = simd_normalize(wish) }
        let target = wish * top * (grounded ? 1 : t.airControl)
        var h = SIMD3<Float>(vel.x, 0, vel.z)
        let dv = target - h, step = (grounded ? t.groundAccel : t.airAccel) * dt
        h += simd_length(dv) <= step ? dv : simd_normalize(dv) * step
        if let r = ride { h = roll(r, wish: wish, mag: mag, dt: dt) }
        vel.x = h.x; vel.z = h.z

        // vertical: gravity, jump, double jump
        if grounded && vel.y <= 0 { vel.y = -1 } else { vel.y -= t.gravity * dt }
        if jumpBuffer > 0 {
            if (grounded || coyote > 0) && jumpsUsed == 0 {
                vel.y = (2 * t.gravity * t.jumpPeak).squareRoot(); jumpRising = true; jumpsUsed = 1; jumpBuffer = 0; coyote = 0; airLock = 0.12; kick(.light)
            } else if !grounded && jumpsUsed < 2 {
                vel.y = (2 * t.gravity * t.doubleJumpPeak).squareRoot(); jumpRising = true; jumpsUsed = 2; jumpBuffer = 0; airLock = 0.1; kick(.light)
            }
        }
        if jumpRising, vel.y <= 0 || grounded && airLock == 0 { jumpRising = false }
        if jumpRising, !s.jumpHeld, airLock == 0 { vel.y *= 0.5; jumpRising = false }   // hold to jump higher: a tap is a hop, a hold the full height
        vel.y += pendingLift * dt; pendingLift = 0
        if onRail { vel = railVelocity(room, dt) }
        if vel.y > 0, !onRail, airLock == 0, let sv = state?.velocity.y, sv < vel.y * 0.2 { vel.y = 0 }   // his head met a ceiling

        player.moveCharacter(by: vel * dt, deltaTime: dt, relativeTo: nil) { [weak self] c in MainActor.assumeIsolated { self?.hit(c) } }
        if grounded, !wasGrounded { kick(.soft) }
        wasGrounded = grounded
        let feet = player.position - SIMD3(0, t.capsuleHeight / 2, 0)
        if feet.y < PLWLives.fallY(page: current.page) { fall(feet); return }

        // the hero: turns toward where he goes, plays idle, walking or jump
        let speed = simd_length(SIMD2(vel.x, vel.z))
        // step 1.7: the 40 m drift after a walk (11-18): if he keeps moving with the stick let go, say so once, with where and how fast
        if mag == 0, !onRail, speed > 2 || vel.y > 2 { coasting += dt } else { coasting = 0 }
        if coasting > 0.5, coasting - dt <= 0.5 {
            let p = player.position
            PLWLog.note(String(format: "coasting: %.1f m/s across, %.1f up, grounded %@, at %.0f %.0f %.0f in %@, last hit %@", speed, vel.y, grounded ? "yes" : "no", p.x, p.y, p.z, "\(current)", lastHit))
        }
        if mag > 0.05 { var d = atan2(wish.x, wish.z) + facingOffset - facing; d = atan2(sin(d), cos(d)); facing += d * min(1, dt * 10) }
        if ride != nil { facing = rideYaw }
        lunge = max(0, lunge - dt * 4)
        let turnQ = simd_quatf(angle: facing, axis: [0, 1, 0]), leanQ = simd_quatf(angle: rideLean, axis: [0, 0, 1]), lungeQ = simd_quatf(angle: 0.35 * sin(lunge * .pi), axis: [1, 0, 0])
        visual.orientation = turnQ * leanQ * lungeQ
        let squash: SIMD3<Float> = heldPose == "curl" ? [1.15, 0.55, 1.15] : [1, 1, 1]
        visual.scale += (squash - visual.scale) * min(1, dt * 6)
        let pace = ride == nil ? speed : min(speed, 2)          // on a ride his feet walk the top of it, they do not sprint
        figure.play(figure.pose(grounded: grounded || ride != nil, speed: pace, dt: dt), speed: pace); figure.hold()
        dreamOrb.position = SIMD3(0, 1.05 + dreamRise * 1.1, 0.42)
        dreamOrb.orientation = simd_quatf(angle: clock * 0.5, axis: SIMD3<Float>(0, 1, 0))
        carry.isEnabled = figure.root.isEnabled
        crown.orientation = simd_quatf(angle: clock * 0.35, axis: SIMD3<Float>(0, 1, 0))
        sound.walk(asBall || ride != nil ? 0 : speed, grounded: grounded, area: current, dt: dt)

        // the room
        let local = room.root.convert(position: feet, from: nil)
        // a goal that says "hold ACT" is also met by standing still at it for a moment, as page 1's well always was (his play 12-08: ACT at the crowd did nothing)
        var actHeld = s.actHeld
        if let g = goal(room), g.goal.hint.contains("Hold ACT"), speed < 0.2, simd_length(SIMD2(local.x - g.at.x, local.z - g.at.z)) < g.goal.reach + 3 { stillAtGoal += dt } else { stillAtGoal = 0 }
        if stillAtGoal > 0.6 { actHeld = true }
        let pf = PLWFrame(dt: dt, position: local, velocity: room.root.convert(direction: grounded ? SIMD3(vel.x, 0, vel.z) : vel, from: nil),
                             lookDirection: simd_normalize(room.root.convert(direction: camera.forward(), from: nil)), grounded: grounded,
                             jumpPressed: s.jumpPressed, jumpHeld: s.jumpHeld, actPressed: s.actPressed, actHeld: actHeld, riding: ride?.kind, save: store.save)
        sense(room, at: local + SIMD3(0, 0.9, 0))
        apply(room.step(pf), from: room)
        throwing(room, pressed: s.throwPressed, blocked: onRail || inTunnel || asBall, dt: dt)
        ram(room, from: local, speed: speed)
        moveGuide(room, from: local, dt: dt, hidden: inTunnel)
        if s.actPressed { collectNearest(room, around: local + SIMD3(0, 0.9, 0)) }

        // the camera comes round behind him only while he heads away from it: not while the thumb looks (and 0.8 s after), not on a strafe, not running at it
        let steer: Float = lookIdle < 0.8 || onRail ? 0 : max(0, min(1, s.move.y * 1.25))
        let close = camera.tooClose
        camera.distance = tuning.camDist
        camera.update(dt: dt, hero: player.position, travel: SIMD3(vel.x, 0, vel.z), steer: steer, camera: engine.camera, scene: engine.view?.scene)
        if camera.tooClose != close { figure.setVisible(!camera.tooClose && !camera.firstPerson && !asBall) }
        if caption != nil, clock > captionUntil { caption = nil }
        if t.debug {
            let c = engine.camera.position(relativeTo: nil)
            readout = String(format: "x %.1f  y %.1f  z %.1f  %@  %.1f m/s  cam %.0f %.0f %.0f  %@", local.x, local.y, local.z, grounded ? "ground" : "air", speed, c.x, c.y, c.z, "\(current)")
        }
    }

    /// Out of the room or into a pit. A page with lives takes one and sets him at the last rest; with the last one gone the area begins again from its
    /// entry (the seeds he found stay found). Every other page just puts him back at the last rest.
    private func fall(_ feet: SIMD3<Float>) {
        PLWLog.note("fell out at \(Int(feet.x)) \(Int(feet.y)) \(Int(feet.z)) in \(current)")
        railPoints = []; camera.lean = nil; vel = .zero
        let port = store.save.checkpointArea == current ? store.save.checkpointPort : "start"
        guard PLWLives.plays(page: current.page) else { bot?.fell(feet); place(at: port); return }
        switch lives.lose() {
        case .again(let left):
            bot?.lifeLost(feet, left: left, rest: port)
            say(left == 1 ? "One life left." : "\(left) lives left.")
            place(at: port)
        case .over:
            bot?.lifeLost(feet, left: 0, rest: "start")
            bot?.restarted(seeds: store.save.glyphs.filter { $0.page == current }.count, marks: store.save.marks.count)
            say("Out of lives. The area begins again.")
            ready = false
            travel(to: current, port: "start")
        }
    }

    private func say(_ line: String) {
        guard !quiet else { return }
        caption = line; captionUntil = clock + 4.5
    }

    /// The dream is his to throw once the well gives it, not while it lies buried, and always on a page he jumped ahead to (nothing is locked).
    private var holdsDream: Bool {
        let page = current.page ?? 0
        switch store.save.dream {
        case .carried, .recovered, .embraced: return true
        case .absent: return page >= 2 && page != 5
        case .buried: return page >= 6
        }
    }

    /// Aims, throws and flies the dream; what it hits answers through the room.
    private func throwing(_ room: any PLWRoom, pressed: Bool, blocked: Bool, dt: Float) {
        let can = holdsDream && !blocked, scene = engine.view?.scene
        if can != canThrow { canThrow = can }
        let hand = visual.convert(position: SIMD3<Float>(0, 1.05, 0.42), to: nil), look = camera.forward(), was = thrower.state
        thrower.aim(from: hand, look: look, eye: engine.camera.position(relativeTo: nil), room: room, scene: scene, on: can, dt: dt)
        if can, pressed, let way = thrower.fire(from: hand, look: SIMD3(look.x, max(look.y, 0), look.z), room: room) {
            if ride == nil { facing = atan2(way.x, way.z) + facingOffset }
            lunge = 1; lastThrow = clock; kick(.light); sound.play("plw-step-leaf", volume: 0.7)
        }
        apply(thrower.step(dt: dt, hand: hand, room: room, scene: scene), from: room)
        if let id = thrower.lastHit { kick(.light); bot?.struck(id) }
        if thrower.caught { kick(.soft) }
        if thrower.state != was { updateDreamOrb() }
    }

    /// Rolling into a thing at speed hits it as a throw does, once a second for each.
    private func ram(_ room: any PLWRoom, from local: SIMD3<Float>, speed: Float) {
        guard ride != nil || asBall, speed > 5 else { return }
        for t in room.targets where simd_length(SIMD2(t.at.x - local.x, t.at.z - local.z)) < t.radius + 0.9 && abs(t.at.y - local.y) < 2.2 && clock - (rammed[t.id] ?? -9) > 1 {
            rammed[t.id] = clock; kick(.light); bot?.struck(t.id)
            apply([.burst(at: t.at), .sound("plw-pickup")] + room.struck(t.id, from: local), from: room)
        }
    }

    // MARK: rides (after the two videos he sent 12-25: every ridden thing has its own momentum and turning)

    private func stepOn(_ r: PLWRide, _ e: Entity) {
        guard ride == nil, !asBall, r.radius.isFinite, (0.15...1.2).contains(r.radius) else { return }
        ride = r; rideYaw = facing; rideSpeed = 0; rideTip = 0; rideLean = 0; rideRoll = 0
        e.removeFromParent(); e.position = .zero; e.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        wheel.children.removeAll(); wheel.addChild(e); wheel.position = [0, r.radius, 0]; wheel.isEnabled = true
        figure.root.position.y = r.radius * 2
        kick(.light); say("ACT steps off. Easy on the turns.")
    }

    private func stepOff() {
        guard ride != nil else { return }
        ride = nil; rideLean = 0; rideSpeed = 0
        wheel.children.removeAll(); wheel.isEnabled = false; figure.root.position.y = 0
        vel.y = max(vel.y, 4); airLock = 0.12
    }

    /// The ground speed on a ride: it gathers and gives up speed slowly, turns only as fast as it can, and tips when he asks for too much.
    private func roll(_ r: PLWRide, wish: SIMD3<Float>, mag: Float, dt: Float) -> SIMD3<Float> {
        let want = r.top * mag
        rideSpeed += max(-r.brake * dt, min(r.accel * dt, want - rideSpeed))
        var turned: Float = 0
        if mag > 0.05 {
            var d = atan2(wish.x, wish.z) - rideYaw; d = atan2(sin(d), cos(d))
            turned = max(-r.turn * dt, min(r.turn * dt, d)); rideYaw += turned
            rideTip = abs(d) > 1.1 && rideSpeed > r.top * 0.65 ? rideTip + dt : max(0, rideTip - dt * 2)
        } else { rideTip = max(0, rideTip - dt * 2) }
        let lean = -turned / max(dt, 0.001) * 0.12 * (rideSpeed / max(r.top, 0.1)) * (1 + rideTip * 3)
        rideLean += (lean - rideLean) * min(1, dt * 8)
        rideRoll += rideSpeed * dt / r.radius; wheel.orientation = simd_quatf(angle: rideRoll, axis: [1, 0, 0])
        let out = SIMD3<Float>(sin(rideYaw), 0, cos(rideYaw)) * rideSpeed
        if rideTip > 0.6 { stepOff(); kick(.soft); say("Tipped. Turn it wider.") }
        return out
    }

    /// True when there is no floor a stride ahead of the feet on the way to `aim`: the bot jumps it (a person sees the gold edge and does the same).
    private func pitAhead(from here: SIMD3<Float>, toward aim: SIMD3<Float>) -> Bool {
        guard let scene = engine.view?.scene else { return false }
        let d = SIMD2(aim.x - here.x, aim.z - here.z), l = simd_length(d)
        guard l > 0.05 else { return false }
        let probe = here + SIMD3(d.x / l * 1.6, 0.8, d.y / l * 1.6)
        return scene.raycast(from: probe, to: probe - SIMD3(0, 3.5, 0)).filter { $0.entity.name != "plw.player" && !$0.entity.name.hasPrefix("plw.trigger.") }.isEmpty
    }

    /// The velocity that carries his feet along the rail's room-local points at its speed; clears the rail at the last point.
    private func railVelocity(_ room: any PLWRoom, _ dt: Float) -> SIMD3<Float> {
        railClock += dt
        if railClock > 40 { PLWLog.note("rail let go after 40 s at point \(railIndex) of \(railPoints.count) in \(current)"); railPoints = []; return .zero }   // something stood in the way: his thumbs come back
        let feet = player.position - SIMD3(0, tuning.capsuleHeight / 2, 0)
        let d = room.root.convert(position: railPoints[railIndex], to: nil) - feet
        let dist = simd_length(d), stride = railSpeed * dt
        if dist <= stride {
            railIndex += 1
            if railIndex >= railPoints.count { railPoints = []; jumpsUsed = 0; return .zero }
            return d / max(dt, 0.001)
        }
        return d / dist * railSpeed
    }

    /// Step 1.7: each new solid thing he touches, logged once (name, floor/wall/ceiling, where), so a launch or a snag names its cause.
    private func hit(_ c: CharacterControllerComponent.Collision) {
        let n = c.hitNormal, kind = n.y > 0.7 ? "floor" : n.y < -0.5 ? "ceiling" : "wall"
        let name = c.hitEntity.name.isEmpty ? "unnamed" : c.hitEntity.name
        let key = kind + " " + name
        lastHit = key
        let now = ContinuousClock.now
        if let t = hitTimes[key], now - t < .seconds(2) { return }   // floor and wall alternate every frame against a wall: 500 lines in 3 s
        hitTimes[key] = now
        PLWLog.note(String(format: "hit %@ at %.1f %.1f %.1f, normal y %.2f", key, c.hitPosition.x, c.hitPosition.y, c.hitPosition.z, n.y))
    }

    private func tick(_ dt: Float) {
        statTime += dt; statFrames += 1; statWorst = max(statWorst, dt)
        if statTime >= 0.5 {
            fps = Int((Float(statFrames) / statTime).rounded()); frameMS = statTime / Float(statFrames) * 1000; worstMS = statWorst * 1000
            statTime = 0; statFrames = 0; statWorst = 0
            if let room { updateHint(room, at: player.position - SIMD3(0, tuning.capsuleHeight / 2, 0)) }
        }
    }

    // MARK: commands

    private func apply(_ cmds: [PLWCommand], from room: any PLWRoom) {
        for c in cmds {
            switch c {
            case .completeMoment(let a):
                guard a == room.id, !store.save.completed.contains(a) else { continue }
                store.commit {
                    $0.completed.insert(a)
                    if let p = a.page { $0.unlocks.insert("page\(p)"); $0.reached.insert(a.next) }
                }
                applyLook(); updateDreamOrb(); PLHaptics.keep(); sound.play("plw-beacon")
                PLWLog.note("moment done \(a), \(store.save.completed.count) of 11")
            case .collect(let k):
                guard room.glyphs.contains(where: { $0.key == k }), !store.save.glyphs.contains(k) else { continue }
                store.commit { $0.glyphs.insert(k); $0.packs = ($0.packs ?? 0) + 1; $0.packKeys = ($0.packKeys ?? []) + ["plw-p\(k.page.rawValue)-\(k.slot)"] }   // a seed is a card pack (his ruling 12-08); the key set stays as the count of seeds found
                PLHaptics.keep(); sound.play("plw-pickup"); found += 1
                if PLWLives.plays(page: current.page) { lives.earn() }
                bot?.seed(k.slot)
                goldBurst()
                if let g = room.glyphs.first(where: { $0.key == k })?.glyph {
                    kept = g
                    Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(2.6)); if self?.kept == g { self?.kept = nil } }
                }
            case .mark(let m):
                guard (1...64).contains(m.count), !store.save.marks.contains(m) else { continue }
                store.commit {
                    $0.marks.insert(m)
                    if m.hasPrefix("pack:") { $0.packs = ($0.packs ?? 0) + 1; $0.packKeys = ($0.packKeys ?? []) + [String(m.dropFirst(5))] }   // a pack won in play, kept in the bag until it is opened
                }
                if m.hasPrefix("pack:") { PLHaptics.keep(); sound.play("plw-pickup") }
            case .roomFlag(let a, let f):
                guard a == room.id, (1...64).contains(f.count), !(store.save.roomFlags[a.rawValue]?.contains(f) ?? false) else { continue }
                store.commit { $0.roomFlags[a.rawValue, default: []].insert(f) }
            case .dream(let d):
                let order: [PLWDream] = [.absent, .carried, .buried, .recovered, .embraced]          // a page replayed out of order never moves the dream back
                guard (order.firstIndex(of: d) ?? 0) > (order.firstIndex(of: store.save.dream) ?? 0) else { continue }
                store.commit { $0.dream = d }
                updateDreamOrb(); applyLook()
            case .checkpoint(let a, let port):
                guard a == room.id, room.ports[port] != nil, !(store.save.checkpointArea == a && store.save.checkpointPort == port) else { continue }
                store.commit { $0.checkpointArea = a; $0.checkpointPort = port }
                bot?.rested(port)
            case .camera(let p, let t, let w):
                guard w.isFinite, p.x.isFinite, t.x.isFinite else { continue }
                camera.lean = w > 0 ? PLWCameraRig.Lean(position: room.root.convert(position: p, to: nil), target: room.root.convert(position: t, to: nil), weight: min(1, w)) : nil
            case .lift(let a):
                if a.isFinite { pendingLift = max(0, min(30, a)) }
            case .rail(let pts, let speed):
                guard railPoints.isEmpty, (2...64).contains(pts.count), speed.isFinite, (0.5...40).contains(speed), pts.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { continue }
                railPoints = pts; railIndex = 0; railSpeed = speed; railClock = 0; vel = .zero
            case .heroPose(let name):
                switch name {
                case "curl": heldPose = "curl"     // no curl clip in the pack: the tucked squash below, no invented art
                case "stand": heldPose = nil
                default: break                     // unknown names are ignored
                }
            case .dreamOrbVisible(let on):
                orbOverride = on; updateDreamOrb()
            case .burst(let p):
                if p.x.isFinite, p.y.isFinite, p.z.isFinite { goldBurst(at: p, in: room.root, count: 40) }
            case .ride(let r, let e):
                stepOn(r, e)
            case .raiseDream(let f):
                dreamRise = f.isFinite ? max(0, min(1, f)) : 0
            case .note(let n):
                sound.note(n)
            case .sound(let n):
                if ["plw-pickup", "plw-beacon", "plw-step-brick"].contains(n) { sound.play(n, volume: 0.8) }
            case .caption(let s):
                let line = s.replacingOccurrences(of: "\u{2014}", with: ",")      // house copy: no em dashes, never the word "manifest"
                guard !quiet, !line.isEmpty, line.count <= 140, !line.lowercased().contains("manifest") else { continue }
                caption = line; captionUntil = clock + 4.5
            }
        }
    }

    private func collectNearest(_ room: any PLWRoom, around p: SIMD3<Float>) {
        let near = room.glyphs.filter { !store.save.glyphs.contains($0.key) }.min { simd_distance($0.position, p) < simd_distance($1.position, p) }
        if let g = near, simd_distance(g.position, p) < 1.8 { apply([.collect(g.key)], from: room) }
    }

    private func updateDreamOrb() {
        let d = store.save.dream
        dreamOrb.isEnabled = thrower.state == .held && (orbOverride ?? (d != .embraced && holdsDream))
        crown.isEnabled = d == .carried
        if d == .absent || d == .buried { dreamRise = 0 }
        let c = PLWDreamLook.ringColor(store.save)
        dreamRing.isEnabled = c != nil
        if let c { var m = UnlitMaterial(color: c); m.faceCulling = .none; dreamRing.model?.materials = [m] }
    }

    /// The palette: the room gets its page look; the sky is the page's hue, never black.
    private func applyLook() {
        let look = PLWPalette.look(current, store.save)
        room?.apply(look)
        let c = PLWPalette.saturate(look.fogRGB, look.saturation)
        let ui = UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        engine.view?.environment.background = .color(ui)
        if let tile = tints.tile {
            var m = UnlitMaterial(); m.color = .init(tint: ui, texture: .init(tile, sampler: PLWD.sampler))
            m.textureCoordinateTransform = .init(offset: .zero, scale: [14, 7], rotation: 0); m.faceCulling = .front
            sky.model?.materials = [m]
        }
    }

    private func kick(_ s: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard PLHaptics.on else { return }
        (s == .soft ? softKick : lightKick).impactOccurred()
    }
}

// MARK: remote inspect (his ask 11-18: "give yourself full [access] through the debugger for anything we need this whole build")

extension PLWRuntime {
    /// The fixed commands a session can send through PLWEyes while Debug is on. Every argument is parsed and clamped here;
    /// nothing from the wire runs as code. Answers are plain text, kept under the door's 30,000 characters.
    func inspect(_ cmd: String, _ arg: String) async -> (Bool, String) {
        let w = arg.split(separator: " ").map(String.init)
        func num(_ i: Int, _ lo: Float, _ hi: Float) -> Float? { i < w.count ? Float(w[i]).map { min(hi, max(lo, $0)) } : nil }
        switch cmd {
        case "state":
            return (true, "\(fps) fps, \(frameMS) ms, worst \(worstMS) ms, area \(current), ready \(ready), loadFailed \(loadFailed), notice \(notice ?? "none"), \(readout)")
        case "rooms":
            return (true, "current \(current), hint \(hint)")
        case "ports":
            return (true, (room?.ports.keys.sorted() ?? []).joined(separator: ", "))
        case "go":                                       // go <hub|p1..p11> [port]
            guard let first = w.first?.lowercased() else { return (false, "go <hub|p1..p11> [port]") }
            let area: PLWArea? = first == "hub" ? .hub : first.hasPrefix("p") ? Int(first.dropFirst()).flatMap { PLWArea(rawValue: $0) } : nil
            guard let area else { return (false, "unknown area \(first)") }
            await enter(area, port: w.count > 1 ? w[1] : "start")
            return (true, "now in \(current), ready \(ready)")
        case "walk":                                     // walk <x -1..1> <forward -1..1> <seconds 0..10>
            guard let x = num(0, -1, 1), let y = num(1, -1, 1), let t = num(2, 0, 10) else { return (false, "walk <x> <forward> <seconds>") }
            input.move = SIMD2(x, y)
            try? await Task.sleep(for: .seconds(Double(t)))
            input.move = .zero
            return (true, "walked \(t) s; \(readout)")
        case "jump": input.tapJump(); return (true, "jump pressed")
        case "act": input.act(true); try? await Task.sleep(for: .milliseconds(150)); input.act(false); return (true, "act pressed")
        case "look":                                     // look <yaw degrees> [pitch degrees]
            guard let yaw = num(0, -720, 720) else { return (false, "look <yaw deg> [pitch deg]") }
            camera.yaw = yaw * .pi / 180
            if let p = num(1, -80, 80) { camera.pitch = p * .pi / 180 }
            return (true, "camera yaw \(yaw) pitch \(camera.pitch * 180 / .pi)")
        case "tune":                                     // tune: every value on one line; tune walk|run|look|cam <value>
            if w.isEmpty { return (true, tuning.line) }
            guard w.count == 2 else { return (false, "tune [walk|run|look|cam <value>]") }
            switch w[0] {
            case "walk": guard let v = num(1, 1, 20) else { return (false, "walk 1...20") }; tuning.walk = v
            case "run": guard let v = num(1, 1, 20) else { return (false, "run 1...20") }; tuning.run = v
            case "look": guard let v = num(1, 0.3, 3) else { return (false, "look 0.3...3") }; tuning.look = v
            case "cam": guard let v = num(1, 2, 8) else { return (false, "cam 2...8") }; tuning.camDist = v
            default: return (false, "tune [walk|run|look|cam <value>]")
            }
            tuning.persist(); return (true, tuning.line)
        case "panel":
            tuning.debug = w.first != "off"; tuning.persist(); return (true, "debug panel \(tuning.debug ? "on" : "off")")
        case "hero": return (true, figure.describe())
        case "tree":                                     // tree: the current room's pieces, name, local position, size
            guard let r = room else { return (false, "no room") }
            var lines: [String] = []
            func walkTree(_ e: Entity, _ depth: Int) {
                guard lines.count < 400, depth < 4 else { return }
                let b = e.visualBounds(relativeTo: r.root), p = e.position(relativeTo: r.root)
                lines.append(String(repeating: "  ", count: depth) + "\(e.name.isEmpty ? "-" : e.name) at \(String(format: "%.1f %.1f %.1f", p.x, p.y, p.z)) size \(String(format: "%.1f %.1f %.1f", b.extents.x, b.extents.y, b.extents.z))\(e.isEnabled ? "" : " OFF")\(e.components.has(CollisionComponent.self) ? " solid" : "")")
                for c in e.children { walkTree(c, depth + 1) }
            }
            walkTree(r.root, 0)
            return (true, String(lines.joined(separator: "\n").prefix(29_000)))
        case "bot":                                      // bot on | off: the game plays itself from here; bot alone: its report
            if w.first == "on" { let b = PLWBot(); bot = b; paused = false; b.entered(current); watch(b); return (true, "bot on in \(current)") }
            if w.first == "off" { bot = nil; input.reset(); return (true, "bot off") }
            return (true, String(PLWBot.log.suffix(6000)))
        case "log":
            return (true, String(AppModel.shared.debug.lines.prefix(80).joined(separator: "\n").prefix(29_000)))
        default:
            return (false, "unknown command \(cmd); known: shot state rooms ports go walk jump act look tune panel hero tree bot log")
        }
    }
}
