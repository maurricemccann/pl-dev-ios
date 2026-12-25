import PLDevCore
import RealityKit
import UIKit
import simd

/// The dream in the air (his words 12-25). It leaves his hands toward what the gold ring marks, answers what it touches through `PLWRoom.struck`, and always comes
/// back to him: a wall, the end of its reach or a hit turns it round, so it can never be lost. World space, metres. The rules are `PLWThrow` in PLDevCore.
@MainActor final class PLWThrower {
    enum State { case held, out, back }
    typealias V = SIMD3<Float>

    private(set) var state: State = .held
    private(set) var aimed: String?                 // what a throw would hit now
    private(set) var lastHit: String?               // what it hit this frame
    private(set) var caught = false                 // true for the one frame it lands back in his hands
    let root = Entity()
    private let orb = ModelEntity()
    private var ring = ModelEntity(), dots: [ModelEntity] = [], past: [V] = []
    private var at = V.zero, dir = V(0, 0, -1), flown: Float = 0, aimClock: Float = 0, clock: Float = 0, homing: String?

    func build(skin: RealityKit.Material) async {
        root.name = "plw.throw"
        orb.model = ModelComponent(mesh: .generateSphere(radius: 0.24), materials: [skin])
        let light = Entity(); light.components.set(PointLightComponent(color: UIColor(red: 1, green: 0.84, blue: 0.45, alpha: 1), intensity: 9000, attenuationRadius: 6)); orb.addChild(light)
        orb.isEnabled = false; root.addChild(orb)
        ring = await PLWDreamLook.ring()
        ring.model?.materials = [UnlitMaterial(color: UIColor(red: 1, green: 0.84, blue: 0.38, alpha: 1))]
        ring.isEnabled = false; root.addChild(ring)
        for k in 0..<8 {
            let d = ModelEntity(mesh: .generateSphere(radius: 0.13 - Float(k) * 0.013), materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.84, blue: 0.42, alpha: 1))])
            d.isEnabled = false; root.addChild(d); dots.append(d)
        }
    }

    func reset() { state = .held; aimed = nil; homing = nil; caught = false; lastHit = nil; orb.isEnabled = false; ring.isEnabled = false; past = []; dots.forEach { $0.isEnabled = false } }

    /// Marks what a throw would hit: the best thing near the middle of the view with nothing solid in between. Looked up ten times a second.
    func aim(from hand: V, look: V, eye: V, room: any PLWRoom, scene: RealityKit.Scene?, on: Bool, dt: Float) {
        clock += dt; aimClock -= dt
        guard on, state == .held else { aimed = nil; ring.isEnabled = false; return }
        let things = room.targets
        if aimClock <= 0 {
            aimClock = 0.1
            let spots = things.map { room.root.convert(position: $0.at, to: nil) }
            aimed = PLWThrow.rank(from: hand, look: look, things: spots).prefix(4).first { clear(hand, spots[$0], things[$0].radius, scene) }.map { things[$0].id }
        }
        guard let t = things.first(where: { $0.id == aimed }) else { ring.isEnabled = false; return }
        let p = room.root.convert(position: t.at, to: nil), to = eye - p, l = simd_length(to)
        ring.isEnabled = l > 0.3
        guard l > 0.3 else { return }
        ring.position = p + to / l * (t.radius + 0.1)
        ring.orientation = simd_quatf(from: [0, 1, 0], to: to / l)
        ring.scale = V(repeating: max(1.2, t.radius * 2.6) * (1 + 0.07 * sin(clock * 5)))
    }

    private func clear(_ a: V, _ b: V, _ radius: Float, _ scene: RealityKit.Scene?) -> Bool {
        let l = simd_distance(a, b)
        return !solids(a, b, scene).contains { $0.distance < l - radius - 0.35 }
    }

    private func solids(_ a: V, _ b: V, _ scene: RealityKit.Scene?) -> [CollisionCastHit] {
        guard let scene, simd_distance(a, b) > 0.01 else { return [] }
        return scene.raycast(from: a, to: b).filter { $0.entity.name != "plw.player" && !$0.entity.name.hasPrefix("plw.trigger.") }
    }

    /// Lets it go. Returns the way it went, so he can turn that way, or nil when it is already in the air.
    func fire(from hand: V, look: V, at id: String? = nil, room: any PLWRoom) -> V? {
        guard state == .held else { return nil }
        homing = id ?? aimed
        let to = room.targets.first { $0.id == homing }.map { room.root.convert(position: $0.at, to: nil) - hand } ?? look + [0, 0.06, 0]
        guard simd_length_squared(to) > 1e-6 else { return nil }
        dir = simd_normalize(to); at = hand; flown = 0; past = []; state = .out
        orb.position = at; orb.isEnabled = true; ring.isEnabled = false
        return dir
    }

    func step(dt: Float, hand: V, room: any PLWRoom, scene: RealityKit.Scene?) -> [PLWCommand] {
        caught = false; lastHit = nil
        var out: [PLWCommand] = []
        switch state {
        case .held:
            if !past.isEmpty { past.removeLast() }
        case .out:
            let things = room.targets
            if let t = things.first(where: { $0.id == homing }) {       // people sway and step: it follows the one it was meant for
                let d = room.root.convert(position: t.at, to: nil) - at
                if simd_length_squared(d) > 1e-6 { dir = simd_normalize(dir + (simd_normalize(d) - dir) * min(1, dt * 9)) }
            }
            let next = at + dir * PLWThrow.speed * dt
            if let t = things.first(where: { PLWThrow.touches(from: at, to: next, centre: room.root.convert(position: $0.at, to: nil), radius: $0.radius) }) {
                out += [.burst(at: t.at), .sound("plw-pickup")] + room.struck(t.id, from: room.root.convert(position: hand, from: nil))
                lastHit = t.id; state = .back
            } else if let wall = solids(at, next, scene).min(by: { $0.distance < $1.distance }) {
                at = wall.position + wall.normal * 0.3
                out += [.burst(at: room.root.convert(position: at, from: nil)), .sound("plw-step-brick")]
                state = .back
            } else {
                at = next; flown += PLWThrow.speed * dt
                if flown > PLWThrow.range { state = .back }
            }
        case .back:                                                     // home, through anything: it is a dream
            let d = hand - at, l = simd_length(d), stride = PLWThrow.homeSpeed * dt
            if l <= max(stride, 0.35) { state = .held; caught = true; orb.isEnabled = false; homing = nil } else { at += d / l * stride }
        }
        if state != .held { past.insert(at, at: 0); if past.count > dots.count * 2 { past.removeLast() } }
        orb.position = at
        orb.orientation = simd_quatf(angle: clock * 9, axis: simd_normalize([0.4, 1, 0.2]))
        for (k, d) in dots.enumerated() {
            let i = k * 2 + 1
            d.isEnabled = i < past.count
            if i < past.count { d.position = past[i] }
        }
        return out
    }
}
