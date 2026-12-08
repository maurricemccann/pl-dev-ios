import Foundation
import RealityKit
import simd

/// v2's crowd: him and her dancing round the Heart. Walk up to one and they stop, turn and say one of his starred lines.
@MainActor final class PLWCrowd {
    let root = Entity()
    private var folk: [(figure: PLWHeroFigure, at: SIMD3<Float>, home: Float)] = []
    private var talking: Int?
    private var lines: [String] = []

    func load() async {
        if let u = Bundle.main.url(forResource: "plw-lines", withExtension: "json") ?? Bundle.main.url(forResource: "plw-lines", withExtension: "json", subdirectory: "PLWorld"),
           let d = try? Data(contentsOf: u) { lines = ((try? JSONDecoder().decode([String].self, from: d)) ?? []).shuffled() }
        let cast: [(PLWHero, String, PLWHeroLook, Float)] = [(.glyphGuy, "samba", .marble, 15), (.glyphGirl, "hip-hop-dancing", .polished, 75), (.glyphGuy, "house-dancing", .chrome, 135),
                                                             (.glyphGirl, "northern-soul-spin", .clay, 255), (.glyphGuy, "silly-dancing", .glaze, 315)]
        for (who, dance, look, angle) in cast {
            let f = PLWHeroFigure()
            await f.load(who, height: 1.7, clips: [(.idle, "idle"), (.dance, dance)])
            guard root.parent != nil else { return }                       // he left while it loaded
            if f.missing { continue }
            f.wear(look); f.play(.dance)
            let p = PLWMath.world(13, angle), home = atan2(-p.x, -p.z)
            let spot = Entity(); spot.position = p; spot.addChild(f.root); root.addChild(spot)
            f.root.orientation = simd_quatf(angle: home, axis: SIMD3<Float>(0, 1, 0))
            let body = Entity(); body.position = p + SIMD3<Float>(0, 0.85, 0)
            PLWSolid.make(body, shapes: [ShapeResource.generateCapsule(height: 1.7, radius: 0.35)]); root.addChild(body)
            folk.append((f, p, home))
        }
    }

    /// His next starred line, in a shuffled round.
    func line() -> String? {
        guard let l = lines.popLast() else { return nil }
        lines.insert(l, at: 0); return l
    }

    func step(_ at: SIMD3<Float>, dt: Float) -> [PLWCommand] {
        var out: [PLWCommand] = []
        let near = folk.indices.map { ($0, simd_distance(folk[$0].at, at)) }.min { $0.1 < $1.1 }
        if let t = talking, simd_distance(folk[t].at, at) > 2.6 { folk[t].figure.play(.dance); talking = nil }
        if talking == nil, let near, near.1 < 1.8 {
            talking = near.0; folk[near.0].figure.play(.idle)
            if let l = line() { out.append(.caption(l)) }
        }
        for (i, p) in folk.enumerated() {
            let d = at - p.at, want = simd_quatf(angle: i == talking ? atan2(d.x, d.z) : p.home, axis: SIMD3<Float>(0, 1, 0))
            p.figure.root.orientation = simd_slerp(p.figure.root.orientation, want, min(1, dt * 5))
            p.figure.hold()
        }
        return out
    }
}
