import RealityKit
import UIKit
import simd

/// Page 1's play (design phase 1, S368): the world answers every touch, and the cave asks for four small things before the well: ring the bells in the order
/// the dream hums them, catch the falling seeds, push the sphere onto its mark, fetch the small sphere from the balcony for the small one at the ramp's foot.
/// In the hidden north tunnel a friend stands under a drip: shelter it and it leaves a pack. Every tunnel pit has a piece of play equipment that reacts, the first one
/// (a swing) carries him across if he holds ACT near it, and a bouncy pad hops him. Nothing here has collision, so the floor, the pits and the bot are as they were.
/// The numbers and the small rules are `PLWBirthPlay` in PLDevCore, tested there. Local frame, metres.
@MainActor final class P1Play {
    private typealias P = PLWBirthPlay
    private final class Sway {
        let e: Entity, rest: simd_quatf, base: SIMD3<Float>, at: SIMD3<Float>, phase: Float, amp: Float, speed: Float, axis: SIMD3<Float>, bob: Float
        var kick: Float = 0, inside = false
        init(_ e: Entity, at: SIMD3<Float>, phase: Float = 0, amp: Float, speed: Float = 1.3, axis: SIMD3<Float> = [1, 0, 0], bob: Float = 0) {
            self.e = e; rest = e.orientation; base = e.position; self.at = at; self.phase = phase; self.amp = amp; self.speed = speed; self.axis = axis; self.bob = bob
        }
    }

    private var sways: [Sway] = [], t: Float = 0, said: Set<String> = [], done: Set<String> = []
    private let gold = UnlitMaterial(color: UIColor(red: 1, green: 0.82, blue: 0.35, alpha: 1)), dim = UnlitMaterial(color: UIColor(red: 0.5, green: 0.42, blue: 0.2, alpha: 1))
    private let drip = UnlitMaterial(color: UIColor(red: 0.85, green: 0.92, blue: 1, alpha: 1))
    private var polished = PhysicallyBasedMaterial()

    // the bells
    private var bellE: [ModelEntity] = [], bells = PLWBells(), onBell: Int?, bellKick: [Float] = [0, 0, 0, 0], glowing = -1
    // the catch
    private var seeds: [ModelEntity] = [], dropI = 0, dropT: Float = -1.5, dropY: Float = 0, caught = 0, catchWait: Float = 0
    private let hang = Entity()
    // the push
    private let ball = ModelEntity(), ring = ModelEntity()
    private var ballAt: (x: Float, z: Float) = P.sphereStart, ballSpin: Float = 0
    // the fetch
    private let being = Entity(), fetchBall = ModelEntity()
    private var fetchState = 0   // 0 waiting, 1 carried
    private var beingBase = SIMD3<Float>.zero
    // the protect
    private let friend = Entity(), dropE = ModelEntity()
    private var shelter: Float = 0, dripY: Float = 0
    // the equipment
    private var swing: (a: SIMD3<Float>, b: SIMD3<Float>, mid: SIMD3<Float>)?, swingNear = false
    private var pad: SIMD3<Float>?, padOn = false, padLift: Float = 0

    func restore(_ marks: Set<String>) {
        done = marks
        if done.contains("p1.push") { ballAt = P.pushMark; ball.position = [P.pushMark.x, 0.45, P.pushMark.z]; ring.model?.materials = [gold] }
        if done.contains(P.packMark) { friend.isEnabled = false }
        if done.contains("p1.fetch") { fetchBall.isEnabled = false }
        glowBell()
    }

    func unload() {
        sways.removeAll(); bellE.removeAll(); seeds.removeAll(); said.removeAll(); done.removeAll(); bells = PLWBells(); onBell = nil; bellKick = [0, 0, 0, 0]; glowing = -1
        dropI = 0; dropT = -1.5; caught = 0; catchWait = 0; fetchState = 0; shelter = 0; swing = nil; pad = nil; padOn = false; padLift = 0; t = 0
        ballAt = P.sphereStart
    }

    // MARK: build

    func build(into root: Entity, mats: P1Materials) async throws {
        polished = mats.polished
        let cream = mats.cream
        func add(_ e: Entity, _ p: SIMD3<Float>) { e.position = p; root.addChild(e) }

        // the bells: four on the cave floor, the next one glowing
        for b in P.bells {
            let e = ModelEntity(mesh: .generateSphere(radius: 0.38), materials: [polished]); e.scale = [1, 0.8, 1]; add(e, [b.x, 0.4, b.z]); bellE.append(e)
        }

        // the catch: a root hangs from the dark with a bulb at its end; the seeds fall from the bulb
        let rootE = ModelEntity(mesh: .generateCylinder(height: 6, radius: 0.06), materials: [cream]); rootE.position = [0, 3, 0]; hang.addChild(rootE)
        hang.addChild({ let b = ModelEntity(mesh: .generateSphere(radius: 0.26), materials: [gold]); b.position = [0, -0.05, 0]; return b }())
        add(hang, [P.catchAt.x, P.dropHeight + 0.05, P.catchAt.z])
        sways.append(Sway(hang, at: [P.catchAt.x, 0, P.catchAt.z], amp: 0.05, speed: 0.9, axis: [0, 0, 1]))
        for _ in P.catchOffsets { let s = ModelEntity(mesh: .generateSphere(radius: 0.15), materials: [gold]); s.isEnabled = false; root.addChild(s); seeds.append(s) }

        // the push: a sphere and a ring on the floor
        ball.model = ModelComponent(mesh: .generateSphere(radius: 0.45), materials: [cream]); add(ball, [P.sphereStart.x, 0.45, P.sphereStart.z])
        ring.model = ModelComponent(mesh: .generateCylinder(height: 0.03, radius: 0.75), materials: [dim]); add(ring, [P.pushMark.x, 0.02, P.pushMark.z])

        // the fetch: the small one is his Glyph Guy silhouette; the sphere lies on the balcony
        let guy = try await Self.glyph("glyph-guy", height: 1.3, aspect: 256.0 / 640)
        being.addChild(guy); being.components.set(BillboardComponent()); beingBase = [P.being.x, 0.75, P.being.z]; add(being, beingBase)
        sways.append(Sway(being, at: [P.being.x, 0, P.being.z], amp: 0, speed: 2.2, bob: 0.08))
        fetchBall.model = ModelComponent(mesh: .generateSphere(radius: 0.2), materials: [gold])
        let top = PLWRoomP1.rampPoint(1); add(fetchBall, [top.x, top.y + 0.45, top.z])

        // the protect: a friend in the hidden north tunnel and the drip over it
        let fr = try await Self.glyph("love-yourself", height: 0.9, aspect: 593.0 / 640)
        friend.addChild(fr); friend.components.set(BillboardComponent()); add(friend, [P.friend.x, P.friend.y + 0.55, P.friend.z])
        dropE.model = ModelComponent(mesh: .generateSphere(radius: 0.06), materials: [drip]); add(dropE, [P.friend.x, P.friend.y + 3, P.friend.z])

        // chimes along both tunnels: the eye always has something moving
        let T = PLWBirthRoute.self
        func at(_ side: Float, _ s: Float) -> (p: SIMD3<Float>, h: SIMD3<Float>, r: SIMD3<Float>) {
            let line = T.tube(side: side), m = T.along(line, s / T.length(line)), h = SIMD3<Float>(m.heading.x, 0, m.heading.z)
            return (SIMD3<Float>(m.point.x, 0, m.point.z), h, SIMD3<Float>(-h.z, 0, h.x))
        }
        for side: Float in [1, -1] {
            for (k, s) in [Float(7), 21, 36].enumerated() {
                let q = at(side, s), lateral: Float = (k % 2 == 0 ? 3.3 : -3.3)
                let h = Entity(); h.position = q.p + q.r * lateral + [0, 4.6, 0]
                let string = ModelEntity(mesh: .generateCylinder(height: 1.4, radius: 0.012), materials: [cream]); string.position = [0, -0.7, 0]
                let bell = ModelEntity(mesh: .generateSphere(radius: 0.2), materials: [polished]); bell.position = [0, -1.45, 0]
                h.addChild(string); h.addChild(bell); root.addChild(h)
                sways.append(Sway(h, at: h.position, phase: Float(k) * 1.7 + side, amp: 0.1, speed: 1.1, axis: [1, 0, 1]))
            }
        }

        // pit 1 (north tunnel): a swing, a frame across the tunnel and a seat that swings over the gap
        do {
            let (a, b) = T.pits[0], mid = (a + b) / 2, q = at(1, mid), yaw = simd_quatf(angle: atan2(q.h.x, q.h.z), axis: [0, 1, 0])
            for sgn: Float in [-1, 1] {
                let post = ModelEntity(mesh: .generateBox(size: [0.28, 3.9, 0.28]), materials: [cream]); add(post, q.p + q.r * (3.6 * sgn) + [0, 1.95, 0]); post.orientation = yaw
            }
            let beam = ModelEntity(mesh: .generateBox(size: [7.4, 0.22, 0.22]), materials: [cream]); beam.orientation = yaw; add(beam, q.p + [0, 3.9, 0])
            let hold = Entity(); hold.position = q.p + [0, 3.9, 0]; hold.orientation = yaw
            let chain = ModelEntity(mesh: .generateCylinder(height: 3.0, radius: 0.02), materials: [polished]); chain.position = [0, -1.5, 0]
            let seat = ModelEntity(mesh: .generateBox(size: [0.9, 0.08, 0.4]), materials: [polished]); seat.position = [0, -3.0, 0]
            hold.addChild(chain); hold.addChild(seat); root.addChild(hold)
            sways.append(Sway(hold, at: q.p + [0, 0, 0], amp: 0.45, speed: 1.6, axis: [1, 0, 0]))
            let p0 = at(1, a - 1.5).p, p1 = q.p, p2 = at(1, b + 1.5).p
            swing = (p0, p2, p1)
        }
        // pit 2 (north tunnel): a bouncy pad well before the edge, ringed in gold
        do {
            let q = at(1, 39), padE = ModelEntity(mesh: .generateCylinder(height: 0.1, radius: 1.0), materials: [polished]); add(padE, q.p + [0, 0.05, 0])
            let rim = ModelEntity(mesh: .generateCylinder(height: 0.06, radius: 1.12), materials: [gold]); rim.position = [0, -0.02, 0]; padE.addChild(rim)
            sways.append(Sway(padE, at: q.p, amp: 0, speed: 3, bob: 0.05)); pad = q.p
        }
        // pit 3 (south tunnel): a see-saw beside the way; pit 4: three stepping posts that bob
        do {
            let q = at(-1, (T.pits[0].0 + T.pits[0].1) / 2), yaw = simd_quatf(angle: atan2(q.h.x, q.h.z), axis: [0, 1, 0])
            let base = ModelEntity(mesh: .generateBox(size: [0.5, 0.45, 0.5]), materials: [cream]); add(base, q.p + q.r * 3.8 + [0, 0.22, 0])
            let plank = ModelEntity(mesh: .generateBox(size: [0.55, 0.1, 3.6]), materials: [polished]); plank.position = q.p + q.r * 3.8 + [0, 0.52, 0]; plank.orientation = yaw; root.addChild(plank)
            sways.append(Sway(plank, at: q.p + q.r * 3.8, amp: 0.1, speed: 1.4, axis: [1, 0, 0]))
        }
        do {
            let c = (T.pits[1].0 + T.pits[1].1) / 2
            for (k, ds) in [Float(-1.4), 0, 1.4].enumerated() {
                let q = at(-1, c + ds), post = ModelEntity(mesh: .generateCylinder(height: 0.7, radius: 0.32), materials: [k == 1 ? gold : polished])
                add(post, q.p + q.r * 3.8 + [0, 0.35, 0]); sways.append(Sway(post, at: q.p + q.r * 3.8, phase: Float(k) * 2.1, amp: 0, speed: 1.8, bob: 0.1))
            }
        }
        glowing = -1; restore(done)   // a restore that came before the build lands now
    }

    private static func glyph(_ name: String, height h: Float, aspect: Float) async throws -> ModelEntity {
        var m = UnlitMaterial(); m.faceCulling = .none
        m.color = .init(tint: .white, texture: .init(try await P1Materials.load("plw-p1-key-\(name)", "png", .color)))
        m.blending = .transparent(opacity: .init(floatLiteral: 1))
        return ModelEntity(mesh: .generatePlane(width: h * aspect, height: h), materials: [m])
    }

    private func glowBell() {
        let want = done.contains("p1.bells") ? -1 : bells.expected
        guard want != glowing else { return }
        glowing = want
        for (i, e) in bellE.enumerated() { e.model?.materials = [i == want ? gold : polished] }
    }

    // MARK: step

    func step(_ f: PLWFrame) -> [PLWCommand] {
        var out: [PLWCommand] = []
        t += f.dt
        let me = SIMD2(f.position.x, f.position.z), feet = f.position.y - 0.9
        func near(_ x: Float, _ z: Float) -> Float { simd_length(me - SIMD2(x, z)) }
        func say(_ id: String, _ line: String) { if said.insert(id).inserted { out.append(.caption(line)) } }

        // every swaying thing: idle motion, a bigger answer when he comes near
        for s in sways {
            let close = simd_length(me - SIMD2(s.at.x, s.at.z)) < 2.6 && abs(feet - s.at.y) < 3
            if close, !s.inside { s.kick = 1 }
            s.inside = close
            s.kick *= max(0, 1 - f.dt * 1.4)
            let a = s.amp * sin(t * s.speed + s.phase) + s.kick * 0.35 * sin(t * 9 + s.phase)
            s.e.orientation = s.rest * simd_quatf(angle: a, axis: simd_normalize(s.axis))
            if s.bob != 0 { s.e.position = s.base + [0, s.bob * (sin(t * s.speed + s.phase) + 2.5 * s.kick * sin(t * 11)), 0] }
        }

        // the swing: hold ACT near it and it carries him across the gap
        if let sw = swing {
            let nearSwing = simd_length(me - SIMD2(sw.mid.x, sw.mid.z)) < 5
            if nearSwing, !swingNear { say("swing", "A swing hangs over the gap. Hold ACT near it.") }
            swingNear = nearSwing
            if nearSwing, f.actPressed, f.grounded {
                let fromA = simd_length(me - SIMD2(sw.a.x, sw.a.z)) < simd_length(me - SIMD2(sw.b.x, sw.b.z))
                let (s0, s1) = fromA ? (sw.a, sw.b) : (sw.b, sw.a)
                out.append(.sound("plw-pickup")); out.append(.rail(points: [s0 + [0, 0.05, 0], sw.mid + [0, 0.9, 0], s1 + [0, 0.05, 0]], speed: 6))
            }
        }
        // the pad: a hop when he steps on it, once a visit
        if let p = pad {
            let on = simd_length(me - SIMD2(p.x, p.z)) < 1.0 && feet < 0.6
            if on, !padOn { padOn = true; padLift = 0.35; out.append(.sound("plw-step-brick")); say("pad", "The pad is springy.") }
            if simd_length(me - SIMD2(p.x, p.z)) > 1.5 { padOn = false }
            if padLift > 0 { padLift -= f.dt; out.append(.lift(26)) }
        }

        // ring the bells
        if !done.contains("p1.bells") {
            for k in bellKick.indices { bellKick[k] *= max(0, 1 - f.dt * 2) }
            var stood: Int?
            for (i, b) in P.bells.enumerated() where near(b.x, b.z) < P.bellReach && abs(feet) < 1.2 { stood = i }
            if let i = stood, i != onBell {
                switch bells.step(i) {
                case .right: bellKick[i] = 1; out.append(.sound("plw-pickup"))
                case .wrong: bellKick = [1, 1, 1, 1]; out.append(.sound("plw-step-brick")); say("bellwrong", "The bells scatter and settle. Start with the gold one.")
                case .done: bellKick[i] = 1; done.insert("p1.bells"); out += [.sound("plw-beacon"), .mark("p1.bells"), .caption("The dream hums back. Every bell, in its turn.")]
                }
                glowBell()
            }
            onBell = stood
            if near(P.bells[0].x, P.bells[0].z) < 12 { say("bells", "Four bells. Step on the gold one, then the one it sings next.") }
            for (i, e) in bellE.enumerated() {
                let k = bellKick[i]; e.scale = [1 + 0.25 * k * sin(t * 20), 0.8 - 0.25 * k * abs(sin(t * 20)), 1 + 0.25 * k * sin(t * 20)]
            }
        }

        // catch the falling: a seed every two seconds from the root; the ones he stands under are kept
        if !done.contains("p1.catch") {
            if catchWait > 0 { catchWait -= f.dt }
            else if near(P.catchAt.x, P.catchAt.z) < 6 {
                say("catch", "Seeds are coming down from the root. Stand under them.")
                dropT += f.dt
                if dropT >= 2.2 { dropT = 0; dropY = P.dropHeight; seeds[dropI].isEnabled = true }
                if dropT >= 0, dropI < seeds.count, seeds[dropI].isEnabled {
                    dropY -= 8 * f.dt
                    let o = P.catchOffsets[dropI]
                    seeds[dropI].position = [P.catchAt.x + o.x, max(dropY, 0.15), P.catchAt.z + o.z]
                    if dropY <= 1.6 {
                        if near(P.catchAt.x + o.x, P.catchAt.z + o.z) < P.catchRadius, feet < 1 { caught += 1; out.append(.sound("plw-pickup")) }
                        else { out.append(.sound("plw-step-brick")) }
                        seeds[dropI].isEnabled = false; dropI += 1; dropT = -0.2
                        if dropI == seeds.count {
                            if caught >= P.catchNeeded { done.insert("p1.catch"); out += [.sound("plw-beacon"), .mark("p1.catch"), .caption("\(caught) kept. They are yours.")] }
                            else { out.append(.caption("They scattered. The root will drop them again.")); catchWait = 3 }
                            dropI = 0; caught = 0; dropT = -1.5
                        }
                    }
                }
            }
        }

        // push to the mark: the sphere rolls ahead of him
        if !done.contains("p1.push") {
            let was = ballAt
            ballAt = PLWPush.sphere(ballAt, player: (me.x, me.y))
            if ballAt.x * ballAt.x + ballAt.z * ballAt.z > 18 * 18 { ballAt = was }
            if abs(ballAt.x - was.x) + abs(ballAt.z - was.z) > 0.0005 { ballSpin += 4 * f.dt; ball.orientation = simd_quatf(angle: ballSpin, axis: [1, 0, 0]) }
            ball.position = [ballAt.x, 0.45, ballAt.z]
            if near(P.sphereStart.x, P.sphereStart.z) < 6 { say("push", "A sphere, and a ring on the floor. Walk it onto the ring.") }
            if simd_length(SIMD2(ballAt.x - P.pushMark.x, ballAt.z - P.pushMark.z)) < P.pushDone {
                ballAt = P.pushMark; ball.position = [P.pushMark.x, 0.45, P.pushMark.z]; ring.model?.materials = [gold]
                done.insert("p1.push"); out += [.sound("plw-beacon"), .mark("p1.push"), .mark(P.pushPackMark), .caption("The ring rang once. It is lit. A pack waits in the bag.")]
            }
        }

        // the fetch: the small one asks, the sphere is on the balcony, he brings it back
        if !done.contains("p1.fetch") {
            if near(P.being.x, P.being.z) < 5 { say("ask", "The small one points up at the balcony, then at you.") }
            if !done.contains("p1.fetchgot") {
                let top = fetchBall.position
                if simd_length(me - SIMD2(top.x, top.z)) < 1.4, abs(feet - (top.y - 0.45)) < 3 {
                    fetchState = 1; done.insert("p1.fetchgot"); out += [.sound("plw-pickup"), .mark("p1.fetchgot"), .caption("It is warm. Take it back down.")]
                }
            } else {
                fetchState = 1
                fetchBall.position = f.position + [0, 0.8, 0]
                if near(P.being.x, P.being.z) < P.fetchReach {
                    done.insert("p1.fetch"); fetchBall.isEnabled = false
                    out += [.sound("plw-beacon"), .mark("p1.fetch"), .caption("The small one takes it and sings one note.")]
                    for s in sways where s.e === being { s.kick = 1 }
                }
            }
        }

        // the protect: stand by the friend while the drip falls, still, and it is sheltered
        if !done.contains(P.packMark) {
            dripY -= 3 * f.dt; if dripY < 0 { dripY = 3 }
            dropE.position = [P.friend.x, P.friend.y + 0.3 + dripY, P.friend.z]
            let close = simd_length(me - SIMD2(P.friend.x, P.friend.z)) < P.shelterReach && abs(feet - P.friend.y) < 2
            if close { say("friend", "Something small stands under a drip. Stay close.") }
            shelter = close ? shelter + f.dt : max(0, shelter - f.dt * 0.5)
            if shelter >= P.shelterSeconds {
                done.insert(P.packMark); friend.isEnabled = false; dropE.isEnabled = false
                out += [.sound("plw-beacon"), .mark(P.packMark), .caption("It is safe. It left a pack where it stood.")]
            }
        }
        return out
    }
}
