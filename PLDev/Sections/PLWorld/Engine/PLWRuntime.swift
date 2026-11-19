import SwiftUI
import RealityKit
import Combine
import UIKit
import simd

/// The integrator: the one place that drives a room. It owns the engine view's frame, the character controller (gravity, double jump, the orb),
/// the camera rig, the triggers, the glyph keys, the save and the palette. A room never touches any of these; it answers `step` and `receive`
/// with commands, and this validates and applies each one (idempotently). It builds the ring (lane B), places each room in it and streams the rooms
/// round him (one built at a time, dropped past 600 m), so he walks hub, tunnels and sectors as one world.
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
    @ObservationIgnored private let ring = PLWRingWorld()
    @ObservationIgnored private var rooms: [PLWArea: any PLWRoom] = [:]       // the rooms built right now (streamed round him)
    @ObservationIgnored private let eyes = PLWEyes()                            // a session's eyes while Debug is on (PLWEyes)
    @ObservationIgnored private var current: PLWArea = .p1                   // the area he is in; kept while he is inside a tunnel
    @ObservationIgnored private var triggerOwner: [String: PLWArea] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?               // at most one room is built at a time
    private var room: (any PLWRoom)? { rooms[current] }
    private static let loadRadius: Float = 200, dropRadius: Float = 260      // metres to a room's centre (the hub counts from its rim)
    @ObservationIgnored private var subs: [Cancellable] = []
    @ObservationIgnored private var active: Set<String> = []    // triggers the player stands in
    @ObservationIgnored private var tunnels = 0

    @ObservationIgnored private var vel = SIMD3<Float>.zero
    @ObservationIgnored private var jumpsUsed = 0
    @ObservationIgnored private var coyote: Float = 0
    @ObservationIgnored private var jumpBuffer: Float = 0
    @ObservationIgnored private var jumpRising = false              // a jump he made is still going up; letting go cuts it short
    @ObservationIgnored private var airLock: Float = 0
    @ObservationIgnored private var wasGrounded = true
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
    @ObservationIgnored private var pendingLift: Float = 0                      // updraft acceleration a room asked for, used on the next frame
    @ObservationIgnored private var railPoints: [SIMD3<Float>] = []             // room-local zip path; empty = not on a rail
    @ObservationIgnored private var railIndex = 0
    @ObservationIgnored private var railSpeed: Float = 0
    private let softKick = UIImpactFeedbackGenerator(style: .soft)
    private let lightKick = UIImpactFeedbackGenerator(style: .light)
    /// glTF models face +Z. If a hero is seen walking backwards on device, this one value (set to .pi) fixes it.
    private let facingOffset: Float = 0

    /// `quiet`: no captions or hints (screenshots). `overview`: the whole ring from above, every tunnel showing.
    let quiet: Bool
    let overview: Bool
    init(store: PLWSaveStore, quiet: Bool = false, overview: Bool = false) { self.store = store; self.quiet = quiet; self.overview = overview }

    // MARK: start, enter, stop

    func start() async {
        guard !started else { return }
        started = true
        let t = tuning
        player.name = "plw.player"
        player.components.set(CharacterControllerComponent(radius: t.capsuleRadius, height: t.capsuleHeight,
                                                           slopeLimit: t.slopeLimitDegrees * .pi / 180, stepLimit: t.stepLimit))
        visual.position.y = -t.capsuleHeight / 2
        player.addChild(visual)
        await figure.load(store.save.hero, height: t.capsuleHeight)
        if figure.missing {
            AppModel.shared.debug.note("plworld", "hero model missing; stand-in shown")
            let skin = SimpleMaterial(color: .systemYellow, roughness: 0.6, isMetallic: false)
            let body = ModelEntity(mesh: .generateCylinder(height: 1.3, radius: 0.28), materials: [skin]); body.position.y = 0.65
            let head = ModelEntity(mesh: .generateSphere(radius: 0.22), materials: [skin]); head.position.y = 1.5
            figure.root.addChild(body); figure.root.addChild(head)
        }
        visual.addChild(figure.root)
        ball.model = ModelComponent(mesh: .generateSphere(radius: 0.55), materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.93, blue: 0.7, alpha: 1))])
        ball.position.y = 0.55; ball.isEnabled = false
        visual.addChild(ball)
        dreamOrb.model = ModelComponent(mesh: .generateSphere(radius: 0.22), materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.9, blue: 0.62, alpha: 1))])
        dreamOrb.isEnabled = false
        player.addChild(dreamOrb)
        engine.add(player)
        engine.add(ring.root)
        await ring.load()
        if overview { engine.camera.camera.far = 6000; visual.isEnabled = false }
        if let scene = engine.view?.scene { listen(scene) }
        await enter(store.save.checkpointArea, port: store.save.checkpointPort)
        engine.onFrame = { [weak self] dt in self?.frame(dt) }
        eyes.start(engine: engine) { [weak self] cmd, arg in await self?.inspect(cmd, arg) ?? (false, "gone") }
    }

    func stop() {
        engine.onFrame = { _ in }
        eyes.stop()
        subs.forEach { $0.cancel() }; subs = []
        loading?.cancel(); loading = nil
        for r in rooms.values { r.unload() }
        rooms = [:]; triggerOwner = [:]; active = []
        store.flush()
    }

    /// Stands the hero on `port` of `area` (building the room first if it is not built) and applies the look.
    func enter(_ area: PLWArea, port: String) async {
        ready = false
        railPoints = []; pendingLift = 0; heldPose = nil; orbOverride = nil; camera.lean = nil
        guard await ensure(area) else { loadFailed = true; return }
        current = area
        store.commit { $0.reached.insert(area) }
        applyLook()
        place(at: port)
        updateDreamOrb()
        ready = true
    }

    // MARK: streaming

    /// Builds `area` if needed; a room that fails to load is replaced by the greybox so there is always ground to stand on.
    private func ensure(_ area: PLWArea) async -> Bool {
        if let l = loading { await l.value }
        if rooms[area] == nil { await build(area) }
        return rooms[area] != nil
    }

    private func build(_ area: PLWArea) async {
        var r: any PLWRoom = PLWRoomRegistry.make(area)
        do { try await r.load() } catch {
            PLWLog.fail("room \(area.rawValue) (greybox stands in)", error)
            r.unload()
            notice = "Area \(area.rawValue) did not load: \(String(describing: error)). A plain room stands in. Settings > Log has the details."
            r = PLWRoomGreybox(area: area)
            do { try await r.load() } catch { PLWLog.fail("greybox for room \(area.rawValue)", error); return }
        }
        guard rooms[area] == nil else { r.unload(); return }
        r.restore(store.save)
        PLWLayout.place(r, under: ring.root)
        solidify(r.root)
        for t in r.triggers { r.root.addChild(triggerEntity(t)); triggerOwner[t.id] = area }
        rooms[area] = r
        r.apply(PLWPalette.look(area, store.save))
    }

    private func drop(_ area: PLWArea) {
        rooms.removeValue(forKey: area)?.unload()
        triggerOwner = triggerOwner.filter { $0.value != area }
        active = active.filter { triggerOwner[$0] != nil }
    }

    private func centre(_ a: PLWArea, from p: SIMD3<Float>) -> Float {
        if a == .hub { return max(0, hypot(p.x, p.z) - PLWRing.hubRadius - 60) }
        return simd_distance(p, PLWLayout.toWorld(page: a.rawValue, local: SIMD3(0, 0, -30)))
    }

    /// Builds the nearest missing room inside the load radius (one at a time), drops those past the drop radius (never the current one).
    private func stream(_ p: SIMD3<Float>) {
        // his ask 11-18 "load one room at a time": the room he is in, plus only the nearest one ahead (so he never walks onto nothing)
        let next = PLWArea.allCases.filter { $0 != current }.min { centre($0, from: p) < centre($1, from: p) }
        for a in rooms.keys where a != current && (a != next || centre(a, from: p) > Self.dropRadius) { drop(a) }
        guard loading == nil, let a = next, rooms[a] == nil, centre(a, from: p) < Self.loadRadius else { return }
        loading = Task { [weak self] in await self?.build(a); self?.loading = nil }
    }

    private func switchTo(_ a: PLWArea) {
        current = a; camera.lean = nil; heldPose = nil; orbOverride = nil; updateDreamOrb()
        store.commit { $0.reached.insert(a) }
        applyLook()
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

    private func triggerEntity(_ t: PLWTrigger) -> Entity {
        let e = Entity()
        e.name = "plw.trigger.\(t.id)"
        e.position = t.center
        e.orientation = simd_quatf(angle: t.yaw, axis: [0, 1, 0])
        e.components.set(CollisionComponent(shapes: [.generateBox(size: t.halfExtents * 2)], mode: .trigger))
        return e
    }

    private func listen(_ scene: RealityKit.Scene) {
        subs.append(scene.subscribe(to: CollisionEvents.Began.self) { [weak self] e in
            MainActor.assumeIsolated { self?.contact(e.entityA, e.entityB, began: true) }
        })
        subs.append(scene.subscribe(to: CollisionEvents.Ended.self) { [weak self] e in
            MainActor.assumeIsolated { self?.contact(e.entityA, e.entityB, began: false) }
        })
    }

    private func contact(_ a: Entity, _ b: Entity, began: Bool) {
        let pair = [a, b]
        guard pair.contains(where: { $0.name == "plw.player" }), let t = pair.first(where: { $0.name.hasPrefix("plw.trigger.") }) else { return }
        let id = String(t.name.dropFirst("plw.trigger.".count))
        guard let owner = triggerOwner[id], let rm = rooms[owner] else { return }
        if began { guard active.insert(id).inserted else { return } } else { guard active.remove(id) != nil else { return } }
        if id.hasPrefix("tunnel") { tunnels = max(0, tunnels + (began ? 1 : -1)) }   // a room's own tunnel trigger also means first person
        apply(rm.receive(PLWTriggerEvent(id: id, phase: began ? .entered : .exited)), from: rm)
    }

    // MARK: the frame

    private func frame(_ rawDt: Float) {
        guard ready else { return }
        let world = player.position
        stream(world)
        if overview {
            ring.tunnels.stream(around: .zero, radius: 5000)
            engine.camera.look(at: [0, 0, 20], from: SIMD3<Float>(0, 1500, 1300) * PLWRing.k, relativeTo: nil)
            return
        }
        let inTunnel = PLWLayout.link(containing: world) != nil                      // inside a ring tunnel: keep the last area, first person
        if !inTunnel { let a = PLWLayout.area(at: world); if a != current, rooms[a] != nil { switchTo(a) } }
        let fp = inTunnel || tunnels > 0
        if fp != camera.firstPerson { camera.firstPerson = fp; figure.setVisible(!fp && !asBall) }
        ring.tunnels.stream(around: world)
        guard let room else { return }
        let dt = min(rawDt, 0.05)                                  // a hitch never throws him through a floor
        clock += dt
        tick(rawDt)
        var s = input.sample()
        camera.yaw += s.lookYaw; camera.pitch += s.lookPitch
        lookIdle = s.lookYaw != 0 || s.lookPitch != 0 ? 0 : lookIdle + rawDt
        let onRail = !railPoints.isEmpty
        if onRail { s.move = .zero; s.jumpPressed = false; s.actPressed = false }   // input is locked until the rail ends

        // the orb: JUMP twice, then ACT within 1.3 s, and he rolls as the dream orb at three times the speed; the same again and he is himself
        if s.jumpPressed { jumpTimes.append(clock); if jumpTimes.count > 3 { jumpTimes.removeFirst() } }
        if s.actPressed, jumpTimes.count >= 2, clock - jumpTimes[jumpTimes.count - 2] < 1.3 {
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
        if feet.y < -80 {                                                        // fell out of the world: back to the last checkpoint, once
            ready = false
            PLWLog.note("fell out at \(Int(feet.x)) \(Int(feet.y)) \(Int(feet.z)) in \(current); back to \(store.save.checkpointArea) \(store.save.checkpointPort)")
            Task { await respawn() }; return
        }

        // the hero: turns toward where he goes, plays idle, walking or jump
        let speed = simd_length(SIMD2(vel.x, vel.z))
        // step 1.7: the 40 m drift after a walk (11-18): if he keeps moving with the stick let go, say so once, with where and how fast
        if mag == 0, !onRail, speed > 2 || vel.y > 2 { coasting += dt } else { coasting = 0 }
        if coasting > 0.5, coasting - dt <= 0.5 {
            let p = player.position
            PLWLog.note(String(format: "coasting: %.1f m/s across, %.1f up, grounded %@, at %.0f %.0f %.0f in %@, last hit %@", speed, vel.y, grounded ? "yes" : "no", p.x, p.y, p.z, "\(current)", lastHit))
        }
        if mag > 0.05 { var d = atan2(wish.x, wish.z) + facingOffset - facing; d = atan2(sin(d), cos(d)); facing += d * min(1, dt * 10) }
        visual.orientation = simd_quatf(angle: facing, axis: [0, 1, 0])
        let squash: SIMD3<Float> = heldPose == "curl" ? [1.15, 0.55, 1.15] : [1, 1, 1]
        visual.scale += (squash - visual.scale) * min(1, dt * 6)
        figure.play(figure.pose(grounded: grounded, speed: speed, dt: dt), speed: speed); figure.hold()
        dreamOrb.position = SIMD3(0.55, t.capsuleHeight / 2 + 0.35 + dreamRise * 1.1 + sin(clock * 1.8) * 0.06, 0)

        // the room
        let local = room.root.convert(position: feet, from: nil)
        let pf = PLWFrame(dt: dt, position: local, velocity: room.root.convert(direction: vel, from: nil),
                             lookDirection: simd_normalize(room.root.convert(direction: camera.forward(), from: nil)), grounded: grounded,
                             jumpPressed: s.jumpPressed, jumpHeld: s.jumpHeld, actPressed: s.actPressed, actHeld: s.actHeld, save: store.save)
        var cmds = room.step(pf)
        for id in active where triggerOwner[id] == current { cmds += room.receive(PLWTriggerEvent(id: id, phase: .stayed)) }
        apply(cmds, from: room)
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
            readout = String(format: "x %.1f  y %.1f  z %.1f  %@  %.1f m/s  cam %.0f %.0f %.0f  rooms %d (%@)", local.x, local.y, local.z, grounded ? "ground" : "air", speed, c.x, c.y, c.z, rooms.count, rooms.keys.map { "\($0)" }.sorted().joined(separator: ","))
        }
    }

    /// The velocity that carries his feet along the rail's room-local points at its speed; clears the rail at the last point.
    private func railVelocity(_ room: any PLWRoom, _ dt: Float) -> SIMD3<Float> {
        let feet = player.position - SIMD3(0, tuning.capsuleHeight / 2, 0)
        let d = room.root.convert(position: railPoints[railIndex], to: nil) - feet
        let dist = simd_length(d), stride = railSpeed * dt
        if dist <= stride {
            railIndex += 1
            if railIndex >= railPoints.count { railPoints = []; jumpsUsed = 0 }
            return d / max(dt, 0.001)
        }
        return d / dist * railSpeed
    }

    private func respawn() async {
        let sv = store.save
        await enter(sv.checkpointArea, port: sv.checkpointPort)
    }

    /// Step 1.7: each new solid thing he touches, logged once (name, floor/wall/ceiling, where), so a launch or a snag names its cause.
    private func hit(_ c: CharacterControllerComponent.Collision) {
        let n = c.hitNormal, kind = n.y > 0.7 ? "floor" : n.y < -0.5 ? "ceiling" : "wall"
        let name = c.hitEntity.name.isEmpty ? "unnamed" : c.hitEntity.name
        let key = kind + " " + name
        guard key != lastHit else { return }
        lastHit = key
        PLWLog.note(String(format: "hit %@ at %.1f %.1f %.1f, normal y %.2f", key, c.hitPosition.x, c.hitPosition.y, c.hitPosition.z, n.y))
    }

    private func tick(_ dt: Float) {
        statTime += dt; statFrames += 1; statWorst = max(statWorst, dt)
        if statTime >= 0.5 {
            fps = Int((Float(statFrames) / statTime).rounded()); frameMS = statTime / Float(statFrames) * 1000; worstMS = statWorst * 1000
            statTime = 0; statFrames = 0; statWorst = 0
        }
    }

    // MARK: commands

    /// A gate is open when its rule says so; with `PLWGating.enforced` off (his ruling 11-17) every gate is open.
    func isOpen(_ g: PLWGate) -> Bool { g.isOpen(store.save) }

    private func apply(_ cmds: [PLWCommand], from room: any PLWRoom) {
        for c in cmds {
            switch c {
            case .completeMoment(let a):
                guard a == room.id, !store.save.completed.contains(a) else { continue }
                store.commit {
                    $0.completed.insert(a)
                    if let p = a.page { $0.unlocks.insert("page\(p)"); $0.reached.insert(PLWArea(rawValue: p + 1) ?? .hub) }
                }
                applyLook(); PLHaptics.keep()
            case .collect(let k):
                guard room.glyphs.contains(where: { $0.key == k }), !store.save.glyphs.contains(k) else { continue }
                store.commit { $0.glyphs.insert(k) }
                PLHaptics.keep()
            case .mark(let m):
                guard (1...64).contains(m.count), !store.save.marks.contains(m) else { continue }
                store.commit { $0.marks.insert(m) }
            case .roomFlag(let a, let f):
                guard a == room.id, (1...64).contains(f.count), !(store.save.roomFlags[a.rawValue]?.contains(f) ?? false) else { continue }
                store.commit { $0.roomFlags[a.rawValue, default: []].insert(f) }
            case .dream(let d):
                guard store.save.dream != d else { continue }
                store.commit { $0.dream = d }
                updateDreamOrb(); applyLook()
            case .checkpoint(let a, let port):
                guard a == room.id, room.ports[port] != nil, !(store.save.checkpointArea == a && store.save.checkpointPort == port) else { continue }
                store.commit { $0.checkpointArea = a; $0.checkpointPort = port }
            case .camera(let p, let t, let w):
                guard w.isFinite, p.x.isFinite, t.x.isFinite else { continue }
                camera.lean = w > 0 ? PLWCameraRig.Lean(position: room.root.convert(position: p, to: nil), target: room.root.convert(position: t, to: nil), weight: min(1, w)) : nil
            case .lift(let a):
                if a.isFinite { pendingLift = max(0, min(30, a)) }
            case .rail(let pts, let speed):
                guard railPoints.isEmpty, (2...64).contains(pts.count), speed.isFinite, (0.5...40).contains(speed), pts.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { continue }
                railPoints = pts; railIndex = 0; railSpeed = speed; vel = .zero
            case .heroPose(let name):
                switch name {
                case "curl": heldPose = "curl"     // no curl clip in the pack: the tucked squash below, no invented art
                case "stand": heldPose = nil
                default: break                     // unknown names are ignored
                }
            case .dreamOrbVisible(let on):
                orbOverride = on; updateDreamOrb()
            case .raiseDream(let f):
                dreamRise = f.isFinite ? max(0, min(1, f)) : 0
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
        dreamOrb.isEnabled = orbOverride ?? (d == .carried || d == .recovered)
        if d == .absent || d == .buried { dreamRise = 0 }
    }

    /// The palette: each built room gets its own page look; the sky is the current page's hue, never black. The ring follows the same saturation.
    private func applyLook() {
        for (a, r) in rooms { r.apply(PLWPalette.look(a, store.save)) }
        let look = PLWPalette.look(current, store.save)
        let c = PLWPalette.saturate(look.fogRGB, look.saturation)
        engine.view?.environment.background = .color(UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1))
        ring.apply(saturation: look.saturation)
        ring.sync(store.save)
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
            return (true, rooms.keys.map { "\($0)" }.sorted().joined(separator: ", ") + "; current \(current)")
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
        case "log":
            return (true, String(AppModel.shared.debug.lines.prefix(80).joined(separator: "\n").prefix(29_000)))
        default:
            return (false, "unknown command \(cmd); known: shot state rooms ports go walk jump act look tune panel hero tree log")
        }
    }
}
