import Foundation
import RealityKit
import simd

// The game over the rooms (S366): what each page is called, what he does there, and the way. Goals point at triggers the rooms already declare,
// so no room had to change.

extension PLWArea {
    private static let names = ["Paradise", "The Birth", "The Look", "The Crowd", "The Hiding", "The Equation", "The Dwarfing", "The Transcendence", "The Launch", "The Rising", "The Homeland", "The Embrace", "The Practice", "The Weight", "The House"]
    var title: String { Self.names[rawValue] }
    var chapter: String { page.map { "Page \($0)" } ?? (self == .hub ? "The hub" : "Free play") }
    var isRegion: Bool { self == .forest || self == .city || self == .luxe }
    var hex: UInt32 {
        switch self {
        case .hub: return 0x64A38A
        case .forest: return 0x1F7A6B
        case .city: return 0x8A2430
        case .luxe: return 0xD69A32
        default: return PLWRing.pageHex[rawValue - 1]
        }
    }
    var next: PLWArea { page == nil || self == .p11 ? .hub : PLWArea(rawValue: rawValue + 1) ?? .hub }
}

struct PLWGoal { let trigger: String, hint: String, reach: Float }

enum PLWJourney {
    static func goal(_ a: PLWArea, _ save: PLWSave, tableSeen: Bool) -> PLWGoal? {
        guard !save.completed.contains(a) else { return nil }
        switch a {
        case .hub: return nil
        case .forest, .city, .luxe: return PLWGoal(trigger: "region.chest", hint: "Find three glyphs. Then ACT at the chest.", reach: 1)
        case .p1:      // the light leads through the four asks first (bells, catch, push, fetch); the well works at any time, nothing is locked
            return PLWBirthPlay.next(marks: save.marks) == nil ? PLWGoal(trigger: "p1.well", hint: "Go to the well. Hold ACT.", reach: 3.2) : nil
        case .p2: return PLWGoal(trigger: "p2.look", hint: "Reach the clearing. Hold ACT, or stand still.", reach: 1.5)
        case .p3: return PLWGoal(trigger: save.roomFlags[3]?.contains("gate0") == true ? "p3.gate1" : "p3.gate0", hint: "Part the crowd. Hold ACT, or stand still.", reach: 4)
        case .p4: return PLWGoal(trigger: "p4.hollow", hint: "Hide the dream in the tree.", reach: 1.2)
        case .p5: return tableSeen ? PLWGoal(trigger: "p5.dig", hint: "Dig in the garden. Hold ACT, or stand still.", reach: 0.9) : PLWGoal(trigger: "p5.table", hint: "Go to the table.", reach: 2.2)
        case .p6: return PLWGoal(trigger: "p6.look", hint: "Stand before the tree.", reach: 1.5)
        case .p7: return PLWGoal(trigger: "p7.summit", hint: "Climb past the doubters to the top.", reach: 1.5)
        case .p8: return PLWGoal(trigger: "p8.test", hint: "Stand still on the gold mark.", reach: 0.9)
        case .p9: return PLWGoal(trigger: "p9.summit", hint: "Climb to the summit.", reach: 1.5)
        case .p10: return PLWGoal(trigger: "p10.bridge", hint: "Cross to the middle of the bridge.", reach: 0.8)
        case .p11: return PLWGoal(trigger: "p11.pierEnd", hint: "Walk to the end of the pier. Stand still.", reach: 1)
        }
    }

    /// The missions that wait after the main one, in turn (spec S368 section 10: the dream is the only giver and it points to each mission in turn).
    /// Never a hidden tunnel. Only pages 1 and 2 have them so far.
    static func sideGoal(_ a: PLWArea, _ save: PLWSave) -> PLWGoal? {
        guard a == .p1 || a == .p2 else { return nil }
        if a == .p1, let ask = PLWBirthPlay.next(marks: save.marks), !save.completed.contains(.p1) {
            switch ask {
            case "p1.bells": return PLWGoal(trigger: ask, hint: "Follow the light. Four bells wait on the floor.", reach: 0.8)
            case "p1.catch": return PLWGoal(trigger: ask, hint: "Follow the light. Something hangs from the dark.", reach: 1.0)
            case "p1.push": return PLWGoal(trigger: ask, hint: "Follow the light. A sphere waits for its ring.", reach: 0.5)
            case "p1.fetchgot": return PLWGoal(trigger: ask, hint: "Follow the light up the ramp. Something lies on the balcony.", reach: 1.0)
            default: return PLWGoal(trigger: ask, hint: "Follow the light. Take it down to the small one.", reach: 1.3)
            }
        }
        guard save.completed.contains(a) else { return nil }
        if a == .p2 {      // the canyon: the ledge (the seed in the gorge lies on the route, so the light does not lead there)
            if !save.glyphs.contains(PLWKey(page: .p2, slot: 2)) { return PLWGoal(trigger: "p2.key2", hint: "Follow the light up the ramp. Look at his three marks.", reach: 1.8) }
            return nil
        }
        if !save.glyphs.contains(PLWKey(page: .p1, slot: 0)) { return PLWGoal(trigger: "p1.key0", hint: "Follow the light down into the root cellar. A seed waits there.", reach: 1.8) }
        return nil
    }

    /// The walk the light takes to a side mission, from the cave mouth to it.
    @MainActor static func sideRoute(_ trigger: String) -> [SIMD3<Float>]? {
        func xyz(_ p: (x: Float, z: Float)) -> SIMD3<Float> { [p.x, 0, p.z] }
        let P = PLWBirthPlay.self
        switch trigger {
        case "p1.bells":      // from the start of the north tunnel (the bot enters here), over the seed on the route, then the four bells in the order they hum
            let tunnel = PLWBirthRoute.tube(side: 1).reversed().map { SIMD3<Float>($0.x, $0.y, $0.z) }
            return tunnel + [[0, 0, 19]] + P.bellOrder.map { xyz(P.bells[$0]) }
        case "p1.catch": return [xyz(P.bells[P.bellOrder[3]]), xyz(P.catchAt)]
        case "p1.push": return [xyz(P.catchAt), [P.pushMark.x, 0, 17], xyz(P.pushEnd)]
        case "p1.fetchgot": return [xyz(P.pushEnd), [-4, 0, 17], [-8, 0, 19]] + (0...14).map { PLWRoomP1.rampPoint(Float($0) / 14) }
        case "p1.fetch": return (0...14).map { PLWRoomP1.rampPoint(1 - Float($0) / 14) } + [xyz(P.being)]
        case "p1.key0":
            let L = PLWBirthLayers.self, d = L.cellarDepth, mid = (L.holeX.0 + L.holeX.1) / 2
            let pts: [(Float, Float, Float)] = [(0, 0, 24), (9.5, 0, 9.5), (13, 0, 2), (L.holeX.0 - 2, 0, -7), (L.holeX.0, 0, -7), (mid, -d / 2, -7), (L.holeX.1, -d, -7),
                                                (L.seedBelow.x - 4, -d, -6), (L.seedBelow.x, L.seedBelow.y, L.seedBelow.z)]
            return pts.map { SIMD3<Float>($0.0, $0.1, $0.2) }
        case "p2.key2":      // the canyon on to the ledge bay, up its ramp and along the ledge
            let R = PLWLookRoute.self, L = PLWLookLayers.self, c = R.at(R.ledgeS), h = L.ledgeHeight
            let tail: [PLWPoint] = [(c.x + L.rampFrom.u, 0, c.z + L.rampFrom.w), (c.x + (L.rampFrom.u + L.rampTo.u) / 2, h / 2, c.z + (L.rampFrom.w + L.rampTo.w) / 2),
                                    (c.x + L.rampTo.u, h, c.z + L.rampTo.w), (c.x + L.seedLedge.u, h, c.z + L.seedLedge.w)]
            return (R.walk(from: R.cellarS - 4, to: R.ledgeS - 12) + tail).map { SIMD3<Float>($0.x, $0.y, $0.z) }
        default: return nil
        }
    }

    /// The tunnels of a place: back to the hub and out to the next page; the hub's eleven doors.
    @MainActor static func passages(_ room: any PLWRoom) -> [PLWPassage] {
        let a = room.id
        if a.isRegion {
            return [PLWPassage(to: .hub, port: "start", at: Transform(rotation: simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))), length: 12)]
        }
        guard let page = a.page else {
            let south = Transform(scale: .one, rotation: PLWMath.rot(PLWMath.yaw(facing: PLWMath.world(1, 180))), translation: PLWMath.world(PLWRing.moatOuter - 0.4, 180))
            let city = [PLWPassage(to: .city, port: "start", at: south, length: 16)]
            return city + (1...11).map { p in
                let th = PLWRing.centerAngle(page: p), out = PLWMath.world(1, th)
                let t = Transform(scale: .one, rotation: PLWMath.rot(PLWMath.yaw(facing: out)), translation: PLWMath.world(PLWRing.moatOuter - 0.4, th))
                return PLWPassage(to: PLWArea(rawValue: p) ?? .p1, port: "start", at: t, length: 16)
            }
        }
        let entry = room.ports["entry"] ?? Transform(rotation: simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0)))
        var list = [PLWPassage(to: .hub, port: "door\(page)", at: entry, length: 12)]
        for (name, to) in [("forest", PLWArea.forest), ("luxe", PLWArea.luxe)] where a == .p11 {          // the Embrace's side mouths
            if let t = room.ports[name] { list.append(PLWPassage(to: to, port: "start", at: t, length: 24)) }
        }
        if let e = room.ports["exit"] { list.append(PLWPassage(to: a.next, port: "start", at: e, length: 24)) }
        return list
    }
}

/// Where the guide light stands: a few metres ahead of him along the room's own path, as far as the goal.
struct PLWWay {
    private let pts: [SIMD3<Float>], run: [Float]
    private var s: Float = 0

    init(_ route: [SIMD3<Float>]) {
        pts = route
        var r: [Float] = [0]
        for i in route.indices.dropFirst() { r.append(r[i - 1] + simd_distance(route[i], route[i - 1])) }
        run = r
    }

    private func at(_ x: Float) -> SIMD3<Float> {
        guard pts.count > 1 else { return pts.first ?? .zero }
        let i = min(pts.count - 1, max(1, run.firstIndex { $0 >= x } ?? pts.count - 1)), l = max(run[i] - run[i - 1], 0.001)
        let t = simd_clamp((x - run[i - 1]) / l, 0, 1)
        return simd_mix(pts[i - 1], pts[i], SIMD3<Float>(repeating: t))
    }

    /// Nearest point of the path, as metres along it, searching only `from` to `to`.
    private func nearest(_ p: SIMD3<Float>, _ from: Float, _ to: Float) -> (s: Float, d: Float) {
        var best: (s: Float, d: Float) = (max(0, from), .greatestFiniteMagnitude)
        for i in pts.indices.dropFirst() where run[i] >= from && run[i - 1] <= to {
            let ab = pts[i] - pts[i - 1], t = simd_clamp(simd_dot(p - pts[i - 1], ab) / max(simd_length_squared(ab), 1e-6), 0, 1)
            let d = simd_distance(p, pts[i - 1] + ab * t)
            if d < best.d { best = (run[i - 1] + t * (run[i] - run[i - 1]), d) }
        }
        return best
    }

    /// The window round his last spot keeps switchbacks and maze walls from stealing the match; far off it, the whole path is searched.
    mutating func aim(_ p: SIMD3<Float>, goal: SIMD3<Float>?, ahead: Float) -> SIMD3<Float> {
        guard pts.count > 1, let total = run.last else { return goal ?? pts.first ?? p }
        var n = nearest(p, s - 6, s + 8)
        if n.d > 8 { n = nearest(p, 0, total) }
        s = n.s
        let end = goal.map { nearest($0, 0, total).s } ?? total
        if s + ahead >= end { return goal ?? at(total) }
        return at(s + ahead)
    }
}
