import PLDevCore
import RealityKit
import UIKit
import simd

/// The play kit (12-25): page 1's playthings made into parts any page can place. A room owns one `PLWPlay`, adds toys to it while it builds, and passes on
/// `targets`, `struck`, `step`, `restore`, `unload` and `quest(_:)`. A toy with an id is a game: finishing it sets the mark "p4.id" in the save, and it is found
/// finished on the next visit. Everything is room-local, metres, feet on the floor. Nothing here has collision, so a toy never blocks the way.
@MainActor final class PLWPlay {
    typealias V = SIMD3<Float>

    @MainActor final class Toy {
        let id: String, hint: String, reach: Float, route: [V]
        var place: () -> V
        var targets: () -> [PLWTarget] = { [] }
        var hit: (Int, V) -> [PLWCommand] = { _, _ in [] }
        var step: (PLWFrame) -> [PLWCommand] = { _ in [] }
        var settle: () -> Void = {}                 // the look of a finished toy
        init(_ id: String, hint: String, reach: Float, route: [V], place: @escaping () -> V) { self.id = id; self.hint = hint; self.reach = reach; self.route = route; self.place = place }
    }

    private final class Sway {
        let e: Entity, rest: simd_quatf, base: V, phase: Float, amp: Float, speed: Float, axis: V, bob: Float
        var kick: Float = 0, inside = false
        init(_ e: Entity, phase: Float, amp: Float, speed: Float, axis: V, bob: Float) {
            self.e = e; rest = e.orientation; base = e.position; self.phase = phase; self.amp = amp; self.speed = speed; self.axis = simd_normalize(axis); self.bob = bob
        }
    }
    private struct Shard { let e: Entity; var v: V; var left: Float }
    private struct Door { let e: Entity, shut: V, by: V, when: [String], line: String; var k: Float = 0; var opening = false }

    static let gold = UnlitMaterial(color: UIColor(red: 1, green: 0.82, blue: 0.35, alpha: 1))
    static let resting = UnlitMaterial(color: UIColor(red: 0.62, green: 0.53, blue: 0.3, alpha: 1))
    static let brass: PhysicallyBasedMaterial = {
        var m = PhysicallyBasedMaterial(); m.baseColor = .init(tint: UIColor(red: 0.86, green: 0.68, blue: 0.36, alpha: 1)); m.roughness = .init(floatLiteral: 0.3); m.metallic = .init(floatLiteral: 0.9)
        return m
    }()

    let page: String, root: Entity
    private(set) var done: Set<String> = []
    private var toys: [Toy] = [], sways: [Sway] = [], shards: [Shard] = [], doors: [Door] = [], extras: [(PLWFrame) -> [PLWCommand]] = []
    private var said: Set<String> = [], t: Float = 0, me = V.zero

    /// `page` is "p4". `root` is the room's root.
    init(_ page: String, in root: Entity) { self.page = page; self.root = root }

    // MARK: what the room passes on

    var targets: [PLWTarget] { toys.flatMap { done.contains($0.id) ? [] : $0.targets() } }

    /// Nil when the id is not one of the kit's (the room then answers it itself).
    func struck(_ id: String, from hand: V) -> [PLWCommand]? {
        let parts = id.split(separator: "#")
        guard parts.count == 2, let n = Int(parts[1]), let toy = toys.first(where: { $0.id == String(parts[0]) }) else { return nil }
        return done.contains(toy.id) ? [] : toy.hit(n, hand)
    }

    /// The first of `ids` (short names, "bells") not finished yet, for the light, the hint and the bot.
    func quest(_ ids: [String]) -> PLWQuest? {
        for id in ids {
            guard let toy = toys.first(where: { $0.id == full(id) }), !done.contains(toy.id) else { continue }
            return PLWQuest(id: toy.id, at: toy.place(), hint: toy.hint, reach: toy.reach, route: toy.route)
        }
        return nil
    }

    func isDone(_ id: String) -> Bool { done.contains(full(id)) }

    func restore(_ marks: Set<String>) {
        done = marks.filter { $0.hasPrefix(page + ".") }
        for toy in toys where done.contains(toy.id) { toy.settle() }
        for i in doors.indices where ready(doors[i]) { shutOff(i); doors[i].k = 1; doors[i].e.position = doors[i].shut + doors[i].by }
    }

    func unload() { toys.removeAll(); sways.removeAll(); shards.removeAll(); doors.removeAll(); extras.removeAll(); said.removeAll(); done.removeAll(); t = 0 }

    func step(_ f: PLWFrame) -> [PLWCommand] {
        t += f.dt; me = f.position
        var out: [PLWCommand] = []
        for s in sways {
            let p = s.e.position(relativeTo: root), close = flat(me, p) < 2.6 && abs(me.y - p.y) < 4
            if close, !s.inside { s.kick = 1 }
            s.inside = close; s.kick *= max(0, 1 - f.dt * 1.4)
            let a = s.amp * sin(t * s.speed + s.phase) + s.kick * 0.3 * sin(t * 9 + s.phase) * (s.amp > 0 ? 1 : 0)
            s.e.orientation = s.rest * simd_quatf(angle: a, axis: s.axis)
            if s.bob != 0 { s.e.position = s.base + [0, s.bob * (sin(t * s.speed + s.phase) + 2 * s.kick * sin(t * 11)), 0] }
        }
        for toy in toys where !done.contains(toy.id) { out += toy.step(f) }
        for x in extras { out += x(f) }
        for i in doors.indices where doors[i].k < 1 && ready(doors[i]) {
            if !doors[i].opening { shutOff(i); out += [.sound("plw-beacon"), .caption(doors[i].line)] }
            doors[i].k = min(1, doors[i].k + f.dt / 1.4)
            let k = doors[i].k; doors[i].e.position = doors[i].shut + doors[i].by * (k * k * (3 - 2 * k))
        }
        for i in shards.indices {
            shards[i].left -= f.dt; shards[i].v.y -= 14 * f.dt
            shards[i].e.position += shards[i].v * f.dt
            shards[i].e.orientation = simd_quatf(angle: t * 7 + Float(i), axis: simd_normalize([1, 0.6, 0.3]))
            shards[i].e.scale = V(repeating: max(0.01, min(1, shards[i].left * 2)))
        }
        if shards.contains(where: { $0.left <= 0 }) { for s in shards where s.left <= 0 { s.e.removeFromParent() }; shards.removeAll { $0.left <= 0 } }
        return out
    }

    // MARK: helpers

    private func full(_ id: String) -> String { page + "." + id }
    private func flat(_ a: V, _ b: V) -> Float { simd_length(SIMD2(a.x - b.x, a.z - b.z)) }
    private func near(_ p: V, _ r: Float, tall: Float = 2.2) -> Bool { flat(me, p) < r && abs(me.y - p.y) < tall }
    /// A line said once a visit.
    func say(_ key: String, _ line: String) -> [PLWCommand] { said.insert(key).inserted ? [.caption(line)] : [] }
    @discardableResult private func put(_ e: Entity, _ p: V) -> Entity { e.position = p; root.addChild(e); return e }
    private func ready(_ d: Door) -> Bool { d.when.allSatisfy { done.contains(full($0)) } }
    private func shutOff(_ i: Int) {
        doors[i].opening = true
        func open(_ e: Entity) { e.components.remove(CollisionComponent.self); e.components.remove(PhysicsBodyComponent.self); e.children.forEach(open) }
        open(doors[i].e)
    }
    @discardableResult private func add(_ toy: Toy) -> Toy { toys.append(toy); if done.contains(toy.id) { toy.settle() }; return toy }
    private func finish(_ toy: Toy, _ line: String, pack: Int?, at p: V) -> [PLWCommand] {
        guard done.insert(toy.id).inserted else { return [] }
        toy.settle()
        var out: [PLWCommand] = [.burst(at: p), .sound("plw-beacon"), .mark(toy.id), .caption(line)]
        if let pack { out.append(.mark("pack:plw-\(page)-\(pack)")) }
        return out
    }
    /// Breaks an entity into eight pieces that fly from where it stood.
    func shatter(_ e: Entity, at p: V, size: Float, look: any RealityKit.Material) {
        e.isEnabled = false
        for k in 0..<8 {
            let a = Float(k) * 0.785, s = ModelEntity(mesh: .generateBox(size: size * (0.22 + 0.05 * Float(k % 3)), cornerRadius: 0.02), materials: [look])
            put(s, p + [cos(a) * size * 0.25, Float(k % 3) * size * 0.2, sin(a) * size * 0.25])
            shards.append(Shard(e: s, v: [cos(a) * 3.2, 4 + Float(k % 4), sin(a) * 3.2], left: 1.5))
        }
    }

    // MARK: toys that move by themselves

    /// Idle motion that answers when he comes near: `amp` radians round `axis`, `bob` metres up and down. Place the entity first.
    func sway(_ e: Entity, amp: Float = 0.08, speed: Float = 1.2, axis: V = [1, 0, 0], bob: Float = 0) {
        sways.append(Sway(e, phase: Float(sways.count) * 1.7, amp: amp, speed: speed, axis: axis, bob: bob))
    }

    /// A springy pad: a hop when he steps on it. `lift` 26 is about 3 m, 30 is the most.
    func pad(at p: V, radius: Float = 1, lift: Float = 26) {
        let e = ModelEntity(mesh: .generateCylinder(height: 0.1, radius: radius), materials: [Self.brass]), rim = ModelEntity(mesh: .generateCylinder(height: 0.06, radius: radius * 1.12), materials: [Self.gold])
        rim.position = [0, -0.02, 0]; e.addChild(rim); put(e, p + [0, 0.05, 0])
        var on = false, left: Float = 0
        extras.append { [unowned self] f in
            var out: [PLWCommand] = []
            let here = near(p, radius, tall: 0.7)
            if here, !on { on = true; left = 0.35; out.append(.note(3)) }
            if !near(p, radius * 1.5, tall: 1.2) { on = false }
            if left > 0 { left -= f.dt; out.append(.lift(lift)) }
            e.scale = [1, left > 0 ? 0.4 : 1, 1]
            return out
        }
    }

    /// A column of rising air: he floats up to `height` while he stands in it.
    func updraft(at p: V, radius: Float, height: Float, lift: Float = 26) {
        for k in 0..<5 {
            let e = ModelEntity(mesh: .generateSphere(radius: 0.09), materials: [Self.gold]); put(e, p)
            let a = Float(k) * 1.256
            extras.append { [unowned self] _ in
                let y = (t * 0.5 + Float(k) * 0.2).truncatingRemainder(dividingBy: 1)
                e.position = p + [cos(a + t) * radius * 0.7, y * height, sin(a + t) * radius * 0.7]
                return []
            }
        }
        extras.append { [unowned self] f in flat(me, p) < radius && f.position.y > p.y - 0.5 && f.position.y < p.y + height ? [.lift(f.velocity.y > 5 ? 14 : lift)] : [] }
    }

    /// Near `at`, ACT carries him along `points` (a swing over a gap, a slide, a zip line). He can take it from either end when `both`.
    func carry(at stands: V, along points: [V], speed: Float, line: String, both: Bool = false) {
        guard points.count > 1 else { return }
        let far = points[points.count - 1], key = "carry\(extras.count)"
        extras.append { [unowned self] f in
            let here = near(stands, 2.4), there = both && near(far, 2.4)
            guard here || there else { return [] }
            var out = say(key, line)
            if f.actPressed, f.grounded, f.riding == nil { out += [.note(2), .rail(points: here ? points : Array(points.reversed()), speed: speed)] }
            return out
        }
    }

    /// A thing to ride. ACT beside it steps on; where he steps off, it waits. `e` is centred on itself with its axle along x (a barrel lying on its side).
    func ride(_ r: PLWRide, _ e: Entity, at p: V, line: String) {
        put(e, p + [0, r.radius, 0])
        var on = false
        extras.append { [unowned self] f in
            if f.riding == r.kind { on = true; e.position = f.position + [0, r.radius, 0]; return [] }
            if on { on = false; e.isEnabled = true }
            guard f.riding == nil, near(e.position - [0, r.radius, 0], 1.8) else { return [] }
            var out = say("ride" + r.kind, line)
            if f.actPressed, f.grounded { let c = e.clone(recursive: true); c.isEnabled = true; e.isEnabled = false; on = true; out.append(.ride(r, c)) }
            return out
        }
    }

    /// A solid thing that slides away by `by` once every game in `when` (short names) is finished. Place the entity first; its collision goes as it opens.
    func door(_ e: Entity, by: V, when: [String], line: String) {
        doors.append(Door(e: e, shut: e.position, by: by, when: when, line: line))
        let i = doors.count - 1
        if ready(doors[i]) { shutOff(i); doors[i].k = 1; e.position += by }
    }

    // MARK: games

    /// Bells rung in order, by stepping on them or by a throw. The next one glows, and each has its own note.
    func bells(_ id: String, at spots: [V], order: [Int]? = nil, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let seq = order ?? Array(spots.indices)
        guard !spots.isEmpty, seq.allSatisfy({ spots.indices.contains($0) }) else { return }
        let es = spots.map { p -> ModelEntity in
            let e = ModelEntity(mesh: .generateSphere(radius: 0.38), materials: [Self.brass]); e.scale = [1, 0.8, 1]; put(e, p + [0, 0.4, 0]); return e
        }
        var next = 0, on: Int?, kick = [Float](repeating: 0, count: spots.count), lit = -1
        let toy = Toy(full(id), hint: hint, reach: 0.8, route: route) { spots[seq[min(next, seq.count - 1)]] }
        func ring(_ i: Int) -> [PLWCommand] {
            kick[i] = 1
            guard i == seq[next] else { next = 0; return [.note(0)] + self.say(id + "wrong", "That one was out of turn. Start with the gold one.") }
            next += 1
            if next == seq.count { return [.note(next)] + self.finish(toy, win, pack: pack, at: spots[i] + [0, 1, 0]) }
            return [.note(next)]
        }
        toy.targets = { spots.indices.map { PLWTarget(id: "\(toy.id)#\($0)", at: spots[$0] + [0, 0.4, 0], radius: 0.45) } }
        toy.hit = { i, _ in spots.indices.contains(i) ? ring(i) : [] }
        toy.step = { [unowned self] f in
            var out: [PLWCommand] = near(spots[0], 9) ? say(id, hint) : []
            let stood = spots.indices.first { near(spots[$0], 1, tall: 1.2) }
            if let i = stood, i != on { out += ring(i) }
            on = stood
            if !done.contains(toy.id), lit != seq[next] { lit = seq[next]; for i in es.indices { es[i].model?.materials = i == lit ? [Self.gold] : [Self.brass] } }
            for i in es.indices { kick[i] *= max(0, 1 - f.dt * 2); let k = kick[i]; es[i].scale = [1 + 0.25 * k * sin(t * 20), 0.8 - 0.25 * k * abs(sin(t * 20)), 1 + 0.25 * k * sin(t * 20)] }
            return out
        }
        toy.settle = { for e in es { e.model?.materials = [Self.gold]; e.scale = [1, 0.8, 1] } }
        add(toy)
    }

    /// A lock the dream opens: hit it `hits` times. `e` nil draws a hanging gold disc. `stand` is where the light and the bot stop to throw.
    func gong(_ id: String, _ e: Entity? = nil, at p: V, radius: Float = 0.7, hits: Int = 1, stand: V, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let disc: Entity = e ?? {
            let holder = Entity(), d = ModelEntity(mesh: .generateCylinder(height: 0.08, radius: radius), materials: [Self.brass]); d.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            let eye = ModelEntity(mesh: .generateCylinder(height: 0.1, radius: radius * 0.35), materials: [Self.gold]); d.addChild(eye); holder.addChild(d)
            let to = stand - p; holder.orientation = simd_quatf(angle: atan2(to.x, to.z), axis: [0, 1, 0])
            return holder
        }()
        if e == nil { put(disc, p) }
        let rest = disc.orientation
        var left = hits, kick: Float = 0
        let toy = Toy(full(id), hint: hint, reach: 1.6, route: route) { stand }
        toy.targets = { [PLWTarget(id: "\(toy.id)#0", at: p, radius: radius)] }
        toy.hit = { [unowned self] _, _ in
            left -= 1; kick = 1
            return left > 0 ? [.note(hits - left), .caption(left == 1 ? "Once more." : "\(left) more.")] : [.note(hits + 1)] + finish(toy, win, pack: pack, at: p)
        }
        toy.step = { [unowned self] f in
            kick *= max(0, 1 - f.dt * 1.6); disc.orientation = rest * simd_quatf(angle: 0.06 * sin(t * 1.3) + kick * 0.5 * sin(t * 12), axis: [1, 0, 0])
            return near(stand, 7) ? say(id, hint) : []
        }
        toy.settle = { disc.orientation = rest }
        add(toy)
    }

    /// People in the way. A throw knocks one aside to their `out`, and whoever stands shoulder to shoulder goes with them; the last one down removes `blocker`.
    func crowd(_ id: String, _ people: [(e: Entity, out: V)], blocker: Entity?, stand: V, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let homes = people.map { $0.e.position }
        var gone = [Float](repeating: -1, count: people.count)
        let toy = Toy(full(id), hint: hint, reach: 2, route: route) { stand }
        toy.targets = { people.indices.compactMap { gone[$0] < 0 ? PLWTarget(id: "\(toy.id)#\($0)", at: people[$0].e.position + [0, 0.9, 0], radius: 0.6) : nil } }
        toy.hit = { [unowned self] i, _ in
            guard people.indices.contains(i), gone[i] < 0 else { return [] }
            for k in people.indices where gone[k] < 0 && simd_distance(homes[k], homes[i]) < 1.4 { gone[k] = 0 }
            let left = gone.filter { $0 < 0 }.count
            return left == 0 ? [.note(5)] + finish(toy, win, pack: pack, at: homes[i] + [0, 1, 0]) : [.note(2), .caption(left == 1 ? "One left." : "\(left) still in the way.")]
        }
        toy.step = { [unowned self] _ in near(stand, 8) ? say(id, hint) : [] }
        toy.settle = { blocker?.components.remove(CollisionComponent.self); blocker?.components.remove(PhysicsBodyComponent.self); for k in gone.indices where gone[k] < 0 { gone[k] = 0 } }
        extras.append { f in      // they keep moving after the last one is down
            for k in people.indices where gone[k] >= 0 && gone[k] < 1 {
                gone[k] = min(1, gone[k] + f.dt * 1.8)
                let g = gone[k], e = g * g * (3 - 2 * g)
                people[k].e.position = homes[k] + (people[k].out - homes[k]) * e + [0, sin(g * .pi) * 0.7, 0]
                people[k].e.orientation = simd_quatf(angle: g * 2 * .pi, axis: [0, 1, 0])
            }
            return []
        }
        add(toy)
    }

    /// Things to break with the dream, all of them. The pieces fly. Something can lie under one: `under` shows when that index breaks.
    func smash(_ id: String, _ things: [(e: Entity, radius: Float)], look: any RealityKit.Material, under: (index: Int, e: Entity)? = nil, stand: V, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        var broken: Set<Int> = []
        under?.e.isEnabled = false
        let spots = things.map { $0.e.position(relativeTo: root) }
        let toy = Toy(full(id), hint: hint, reach: 1.6, route: route) { [unowned self] in
            guard let k = spots.indices.filter({ !broken.contains($0) }).min(by: { flat(spots[$0], me) < flat(spots[$1], me) }) else { return stand }
            let d = V(stand.x - spots[k].x, 0, stand.z - spots[k].z), l = simd_length(d)
            return l > 4 ? V(spots[k].x, stand.y, spots[k].z) + d / l * 4 : stand       // a throw's length off the next one, on the side he comes from
        }
        toy.targets = { things.indices.compactMap { broken.contains($0) ? nil : PLWTarget(id: "\(toy.id)#\($0)", at: spots[$0], radius: things[$0].radius) } }
        toy.hit = { [unowned self] i, _ in
            guard things.indices.contains(i), broken.insert(i).inserted else { return [] }
            shatter(things[i].e, at: spots[i], size: things[i].radius * 1.6, look: look)
            if let u = under, u.index == i { u.e.isEnabled = true }
            let left = things.count - broken.count
            return left == 0 ? [.sound("plw-step-brick"), .note(5)] + finish(toy, win, pack: pack, at: spots[i]) : [.sound("plw-step-brick"), .note(broken.count)]
        }
        toy.step = { [unowned self] _ in near(stand, 8) ? say(id, hint) : [] }
        toy.settle = { for (i, x) in things.enumerated() where !broken.contains(i) { x.e.isEnabled = false }; under?.e.isEnabled = true }
        add(toy)
    }

    /// A ball to bring onto a ring, by walking it there or by throwing the dream at it. `e` nil draws a brass sphere.
    func push(_ id: String, _ e: Entity? = nil, radius: Float = 0.45, from: V, to: V, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let ball = e ?? ModelEntity(mesh: .generateSphere(radius: radius), materials: [Self.brass])
        put(ball, from + [0, radius, 0])
        let ring = ModelEntity(mesh: .generateCylinder(height: 0.03, radius: radius + 0.35), materials: [Self.resting]); put(ring, to + [0, 0.02, 0])
        var p = from, v = V.zero, spin = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let roam = simd_distance(from, to) + 6
        let toy = Toy(full(id), hint: hint, reach: 0.5, route: route) { [unowned self] in
            let on = V(to.x - p.x, 0, to.z - p.z), l = simd_length(on), mine = V(p.x - me.x, 0, p.z - me.z), m = simd_length(mine)
            guard l > 0.01, m > 0.01 else { return to }
            return simd_dot(on / l, mine / m) > 0.85 ? to : p - on / l * 1.5       // first round behind the ball, then on to the ring
        }
        toy.targets = { [PLWTarget(id: "\(toy.id)#0", at: p + [0, radius, 0], radius: radius)] }
        toy.hit = { _, hand in let d = V(p.x - hand.x, 0, p.z - hand.z), l = simd_length(d); if l > 0.01 { v = d / l * 7 }; return [.note(1)] }
        toy.step = { [unowned self] f in
            let was = p
            if abs(me.y - p.y) < 1.4 { let q = PLWPush.sphere((p.x, p.z), player: (me.x, me.z), reach: radius + 0.5); p.x = q.x; p.z = q.z }
            p += v * f.dt; v *= max(0, 1 - f.dt * 1.3)
            if flat(p, to) > roam { p = was; v = -v * 0.6 }
            let d = V(p.x - was.x, 0, p.z - was.z), l = simd_length(d)
            if l > 0.0005 { spin = simd_quatf(angle: l / radius, axis: simd_normalize([d.z, 0, -d.x])) * spin; ball.orientation = spin }
            ball.position = p + [0, radius, 0]
            if flat(p, to) < 0.75 { return [.note(4)] + finish(toy, win, pack: pack, at: to + [0, 1, 0]) }
            return near(from, 7) ? say(id, hint) : []
        }
        toy.settle = { ball.position = to + [0, radius, 0]; ring.model?.materials = [Self.gold] }
        add(toy)
    }

    /// Things fall one at a time over `at`; stand under them and keep `need` of `count`.
    func falling(_ id: String, at p: V, count: Int = 6, need: Int = 4, height: Float = 8, spread: Float = 1.2, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let e = ModelEntity(mesh: .generateSphere(radius: 0.17), materials: [Self.gold]); put(e, p); e.isEnabled = false
        let shade = ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.5), materials: [Self.resting]); put(shade, p); shade.isEnabled = false   // where the next one lands
        var i = 0, kept = 0, y = height, rest: Float = 1
        func land(_ k: Int) -> V { let a = Float(k) * 2.4; return p + [cos(a) * spread, 0, sin(a) * spread] }
        let toy = Toy(full(id), hint: hint, reach: 0.4, route: route) { land(i) }
        toy.step = { [unowned self] f in
            guard near(p, 6 + spread) else { e.isEnabled = false; shade.isEnabled = false; return [] }
            var out = say(id, hint)
            shade.isEnabled = true; shade.position = land(i) + [0, 0.02, 0]
            if rest > 0 { rest -= f.dt; e.isEnabled = false; return out }
            e.isEnabled = true; y -= 6.5 * f.dt; e.position = land(i) + [0, max(y, 0.15), 0]
            guard y < 1.5 else { return out }
            if near(land(i), 1.1) { kept += 1; out += [.note(kept), .burst(at: land(i) + [0, 1.4, 0])] } else if y > 0.2 { return out } else { out.append(.note(0)) }
            i += 1; y = height; rest = 0.7
            guard i >= count else { return out }
            if kept >= need { return out + finish(toy, win, pack: pack, at: p + [0, 1, 0]) }
            i = 0; kept = 0; rest = 2
            return out + [.caption("Not enough. They come again.")]
        }
        toy.settle = { e.isEnabled = false; shade.isEnabled = false }
        add(toy)
    }

    /// Someone asks for a thing: he takes it by touch, or knocks it loose with the dream, and brings it back. Sets "id.got" on the way.
    func fetch(_ id: String, item: Entity, at p: V, to: V, hint: String, back: String, win: String, pack: Int? = nil, route: [V] = []) {
        put(item, p)
        let got = full(id) + ".got"
        let toy = Toy(full(id), hint: hint, reach: 1.2, route: route) { [unowned self] in done.contains(got) ? to : V(p.x, p.y, p.z) }
        func take() -> [PLWCommand] { self.done.insert(got); return [.sound("plw-pickup"), .mark(got), .caption(back)] }
        toy.targets = { [unowned self] in done.contains(got) ? [] : [PLWTarget(id: "\(toy.id)#0", at: p, radius: 0.5)] }
        toy.hit = { [unowned self] _, _ in done.contains(got) ? [] : take() }
        toy.step = { [unowned self] f in
            if done.contains(got) {
                let want = me + [0, 2.1, 0]; item.position += (want - item.position) * min(1, f.dt * 7)
                return near(to, 1.6) ? finish(toy, win, pack: pack, at: to + [0, 1, 0]) : []
            }
            item.position = p + [0, 0.12 * sin(t * 2), 0]
            var out = near(to, 6) ? say(id, hint) : []
            if near(p, 1.3, tall: 2.6) { out += take() }
            return out
        }
        toy.settle = { item.position = to + [0, 0.5, 0] }
        add(toy)
    }

    /// Gates to pass in order before the time runs out. The first one starts the clock.
    func race(_ id: String, gates: [V], seconds: Float, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        guard gates.count > 1 else { return }
        let es = gates.map { p -> ModelEntity in let e = ModelEntity(mesh: .generateBox(size: [0.5, 0.5, 0.5], cornerRadius: 0.06), materials: [Self.resting]); put(e, p + [0, 1.6, 0]); return e }
        var next = 0, clock: Float = 0, lit = -1
        let toy = Toy(full(id), hint: hint, reach: 0.6, route: route) { gates[min(next, gates.count - 1)] }
        toy.step = { [unowned self] f in
            var out = near(gates[0], 8) ? say(id, hint) : []
            for (i, e) in es.enumerated() { e.orientation = simd_quatf(angle: t * (i == next ? 3 : 1), axis: simd_normalize([0.5, 1, 0.3])) }
            if next > 0 {
                clock += f.dt
                if clock > seconds { next = 0; clock = 0; out += [.note(0), .caption("Too slow. From the first one again.")] }
            }
            if lit != next { lit = next; for (i, e) in es.enumerated() { e.model?.materials = i == next ? [Self.gold] : [Self.resting]; e.isEnabled = i >= next } }
            if near(gates[next], 1.7, tall: 2.6) {
                next += 1; out += [.note(next), .burst(at: gates[next - 1] + [0, 1.6, 0])]
                if next == gates.count { next = gates.count - 1; return out + finish(toy, win, pack: pack, at: gates[gates.count - 1] + [0, 1.6, 0]) }
            }
            return out
        }
        toy.settle = { for e in es { e.isEnabled = false } }
        add(toy)
    }

    /// Something that runs along a loop and has to be caught: by touch, or by the dream. It runs faster while he is near.
    func chase(_ id: String, _ e: Entity, loop: [V], speed: Float = 3.5, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        guard loop.count > 2 else { return }
        put(e, loop[0])
        var i = 1
        let toy = Toy(full(id), hint: hint, reach: 0.5, route: route) { e.position }
        toy.targets = { [PLWTarget(id: "\(toy.id)#0", at: e.position + [0, 0.5, 0], radius: 0.6)] }
        toy.hit = { [unowned self] _, _ in [.note(5)] + finish(toy, win, pack: pack, at: e.position + [0, 1, 0]) }
        toy.step = { [unowned self] f in
            let d = loop[i] - e.position, l = simd_length(d), v = (near(e.position, 5) ? 1.5 : 1) * speed * f.dt
            if l <= v { i = (i + 1) % loop.count } else { e.position += d / l * v; if abs(d.x) + abs(d.z) > 0.01 { e.orientation = simd_quatf(angle: atan2(d.x, d.z), axis: [0, 1, 0]) } }
            if near(e.position, 0.9) { return [.note(5)] + finish(toy, win, pack: pack, at: e.position + [0, 1, 0]) }
            return near(loop[0], 9) ? say(id, hint) : []
        }
        add(toy)
    }

    /// Stay close to someone for `seconds` in all.
    func shelter(_ id: String, at p: V, seconds: Float = 5, hint: String, win: String, pack: Int? = nil, route: [V] = []) {
        let ring = ModelEntity(mesh: .generateCylinder(height: 0.03, radius: 1.4), materials: [Self.resting]); put(ring, p + [0, 0.02, 0])
        var held: Float = 0
        let toy = Toy(full(id), hint: hint, reach: 1, route: route) { p }
        toy.step = { [unowned self] f in
            let on = near(p, 1.5); held = on ? held + f.dt : max(0, held - f.dt * 0.5)
            ring.scale = V(repeating: 0.4 + 0.6 * min(1, held / seconds)) * [1, 1, 1]
            if held >= seconds { return finish(toy, win, pack: pack, at: p + [0, 1, 0]) }
            return near(p, 5) ? say(id, hint) : []
        }
        toy.settle = { ring.model?.materials = [Self.gold]; ring.scale = [1, 1, 1] }
        add(toy)
    }
}
