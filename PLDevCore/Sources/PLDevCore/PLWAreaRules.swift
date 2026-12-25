import Foundation

// PL World areas that are real levels (spec: vault Plans/SPEC - PL WORLD MISSIONS, CHECKPOINTS AND AREAS (S368), sections 9 and 10).
// Plain numbers and rules only, so they are tested on Linux in CI; the room and the runtime read them.

/// Lives in an area, Crash-style (his ruling 12-16). 3 on entering; a fall costs one; a seed found gives one back, never above 5;
/// at zero the area begins again (the caller starts a new `PLWLives`). Seeds already found stay found.
public struct PLWLives: Equatable, Sendable {
    public static let start = 3, most = 5
    public private(set) var left: Int
    public enum Loss: Equatable, Sendable { case again(Int), over }

    public init(left: Int = PLWLives.start) { self.left = min(max(left, 0), PLWLives.most) }

    public mutating func lose() -> Loss {
        left = max(0, left - 1)
        return left == 0 ? .over : .again(left)
    }

    /// False when the count is already full.
    @discardableResult public mutating func earn() -> Bool {
        guard left < PLWLives.most else { return false }
        left += 1
        return true
    }

    /// Every page plays with lives (12-25: the pages become a real game); the hub and the free-play regions do not.
    public static func plays(page: Int?) -> Bool { page.map { (1...11).contains($0) } ?? false }
    /// How far below the floor counts as a fall: a pit must cost a life in under a second, a room's void may take longer. The tunnels are round, so the
    /// bottom of a pit catches him at -6 (the first playtest, run 49979687239, walked on there at -7); the cellar floor at -4.5 stays above this line.
    public static func fallY(page: Int?) -> Float { page == 1 || page == 2 ? -5.2 : -12 }
}

public typealias PLWPoint = (x: Float, y: Float, z: Float)

/// The main route of page 1, The Birth: a long tunnel in (north), the cave with the well in the middle, a long tunnel out (south).
/// Local frame of the room, metres, the cave at the origin.
public enum PLWBirthRoute {
    public static let caveR: Float = 24, tubeLen: Float = 42, bendAmp: Float = 5, tubeR: Float = 6
    /// A pit is a missing stretch of floor across a tunnel. A jump at walking speed clears about 5.3 m (peak 1.77 m, gravity 18, walk 6).
    public static let pitLength: Float = 3
    /// Where each tunnel's pits start, in metres along the tunnel from the cave mouth.
    public static let pitStarts: [Float] = [13, 28]
    /// The same pits as (from, to) in metres along the tunnel; the floor is missing between the two.
    public static let pits: [(Float, Float)] = pitStarts.map { ($0, $0 + pitLength) }

    /// The tunnel's centre line sideways at `u` (0 at the cave mouth, 1 at the far end): an S that starts and ends straight.
    public static func bend(_ u: Float) -> Float { bendAmp * sin(2 * .pi * u) * sin(.pi * u) }

    /// One tunnel's centre line from the cave mouth outward. `side` is +1 for the north (entry) and -1 for the south (exit).
    public static func tube(side: Float, steps: Int = 84) -> [PLWPoint] {
        (0...steps).map { k in
            let u = Float(k) / Float(steps)
            return (bend(u), 0, side * (caveR + tubeLen * u))
        }
    }

    /// Through the cave: mouth, to the well, round the east of the statue, to the south mouth.
    public static let cave: [PLWPoint] = [(0, 0, 24), (0, 0, 16), (0, 0, 11.2), (2.5, 0, 13.2), (9.5, 0, 9.5), (13, 0, 2), (12, 0, -7), (6, 0, -14.5), (0, 0, -24)]

    /// The whole main route, start to exit.
    public static var route: [PLWPoint] {
        Array(tube(side: 1).reversed()) + cave.dropFirst() + tube(side: -1).dropFirst()
    }

    public static func distance(_ a: PLWPoint, _ b: PLWPoint) -> Float {
        let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }

    public static func length(_ line: [PLWPoint]) -> Float {
        guard line.count > 1 else { return 0 }
        return (1..<line.count).reduce(0) { $0 + distance(line[$1 - 1], line[$1]) }
    }

    /// The point `fraction` (0...1) of the way along a line, with the unit heading there on the floor plane (x, z).
    public static func along(_ line: [PLWPoint], _ fraction: Float) -> (point: PLWPoint, heading: (x: Float, z: Float)) {
        guard line.count > 1 else { return (line.first ?? (0, 0, 0), (0, -1)) }
        let want = length(line) * min(max(fraction, 0), 1)
        var run: Float = 0
        for i in 1..<line.count {
            let l = distance(line[i - 1], line[i])
            if run + l >= want || i == line.count - 1 {
                let t = l > 0 ? min(max((want - run) / l, 0), 1) : 0
                let a = line[i - 1], b = line[i]
                let hx = b.x - a.x, hz = b.z - a.z, hl = max((hx * hx + hz * hz).squareRoot(), 1e-6)
                return ((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t), (hx / hl, hz / hl))
            }
            run += l
        }
        return (line[line.count - 1], (0, -1))
    }

    /// The halfway rest: half the length of the main route, on the floor.
    public static var half: (point: PLWPoint, heading: (x: Float, z: Float)) { along(route, 0.5) }

    /// A line cut into the stretches that keep their floor: `gaps` are (from, to) in metres along the line from its first point.
    public static func pieces(_ line: [PLWPoint], gaps: [(Float, Float)]) -> [[PLWPoint]] {
        guard line.count > 1 else { return [] }
        var run: [Float] = [0]
        for i in 1..<line.count { run.append(run[i - 1] + distance(line[i - 1], line[i])) }
        let total = run[run.count - 1]
        func at(_ s: Float) -> PLWPoint {
            var i = 1
            while i < line.count - 1 && run[i] < s { i += 1 }
            let l = max(run[i] - run[i - 1], 1e-6), t = min(max((s - run[i - 1]) / l, 0), 1)
            let a = line[i - 1], b = line[i]
            return (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
        }
        func slice(_ a: Float, _ b: Float) -> [PLWPoint] {
            var out = [at(a)]
            for i in line.indices where run[i] > a + 0.001 && run[i] < b - 0.001 { out.append(line[i]) }
            out.append(at(b))
            return out
        }
        var out: [[PLWPoint]] = []
        var from: Float = 0
        for g in gaps.sorted(by: { $0.0 < $1.0 }) + [(total, total)] {
            let end = min(g.0, total)
            if end > from + 0.05 { out.append(slice(from, end)) }
            from = max(from, g.1)
        }
        return out
    }
}

/// The layers of page 1 in numbers (spec S368 section 4.7: above ground 4 to 6 m up, below ground 3 to 5 m down, the cut-in about 20 m by 12 m).
public enum PLWBirthLayers {
    /// The west ramp already in the cave ends on a balcony this high.
    public static let balconyHeight: Float = 6
    /// The root cellar: a hole in the east floor (x and z ranges), a ramp down it, and the chamber at the bottom running east.
    public static let cellarDepth: Float = 4.5
    public static let holeX: (Float, Float) = (15, 23), holeZ: (Float, Float) = (-10, -4)
    public static let chamberX: (Float, Float) = (23, 43), chamberZ: (Float, Float) = (-12, 0)
    /// The seed in the chamber, 3 m short of its east wall.
    public static let seedBelow: PLWPoint = (40, -cellarDepth + 1.3, -6)
    /// Two hidden tunnels leave the chamber, each behind a blocker with one of his tiles on it that opens after 2 s of looking (spec 4.8: 10 to 20 m long,
    /// never pointed at by the light). The north one (x = 30) holds the third seed; the south one (x = 36) ends in a quiet alcove with a story line.
    public static let hiddenDoorX: (north: Float, south: Float) = (30, 36)
    public static let hiddenLength: Float = 16, hiddenWidth: Float = 5, lookSeconds: Float = 2
    public static let seedHidden: PLWPoint = (30, -cellarDepth + 1.3, 14)
    public static let alcove: PLWPoint = (36, -cellarDepth, -26)
    public static var rampDegrees: Float { atan(cellarDepth / (holeX.1 - holeX.0)) * 180 / .pi }
    public static var chamberSize: (x: Float, z: Float) { (chamberX.1 - chamberX.0, chamberZ.1 - chamberZ.0) }
}

/// The main route of page 2, The Look: a slot canyon (his S-bend, the clearing, a long straight, a gentle bend, a straight run to the exit arch) and the
/// red tunnel behind it. The centre line is a Catmull-Rom curve through `controls`, resampled to even steps. Metres, local frame, the start at the origin, -Z forward.
public enum PLWLookRoute {
    public static let controls: [(x: Float, z: Float)] = [(0, 0), (0, -6), (1.2, -12), (4.6, -18), (8.4, -23), (10, -28), (10, -42), (10, -54), (10, -66), (10, -80),
                                                           (10, -96), (6, -102), (2, -108), (2, -120), (2, -140)]
    /// The canyon runs to the exit arch at `canyon`; the lined tunnel behind it adds `tunnel`.
    public static let canyon: Float = 138, tunnel: Float = 12, clearingR: Float = 10, bayR: Float = 9, ledgeBayR: Float = 11
    public static var routeLength: Float { canyon + tunnel }
    /// Where the halfway rest stands, metres along the canyon (half of the route, just past the clearing).
    public static var restS: Float { routeLength / 2 }
    /// Pits: the floor is missing between the two (metres along the canyon), across its whole width.
    public static let pits: [(Float, Float)] = [(41, 44), (69, 72), (100, 103)]
    /// The two widened bays, centre in metres along the canyon: the cellar's below ground, the ledge above.
    public static let cellarS: Float = 88, ledgeS: Float = 118

    /// The centre line, resampled so points are at least 5 cm apart, with the arc length at each.
    public static let line: (pts: [PLWPoint], arc: [Float]) = {
        let c = controls, e = [c[0]] + c + [c[c.count - 1]]
        var dense: [(Float, Float)] = []
        for s in 0..<(c.count - 1) {
            let p0 = e[s], p1 = e[s + 1], p2 = e[s + 2], p3 = e[s + 3]
            for k in 0..<60 {
                let t = Float(k) / 60, t2 = t * t, t3 = t2 * t
                func f(_ a: Float, _ b: Float, _ cc: Float, _ d: Float) -> Float { 0.5 * ((2 * b) + (cc - a) * t + (2 * a - 5 * b + 4 * cc - d) * t2 + (3 * b - a - 3 * cc + d) * t3) }
                dense.append((f(p0.x, p1.x, p2.x, p3.x), f(p0.z, p1.z, p2.z, p3.z)))
            }
        }
        dense.append((c[c.count - 1].x, c[c.count - 1].z))
        var pts: [PLWPoint] = [(dense[0].0, 0, dense[0].1)], arc: [Float] = [0]
        for q in dense.dropFirst() {
            let l = pts[pts.count - 1]
            let d = ((q.0 - l.x) * (q.0 - l.x) + (q.1 - l.z) * (q.1 - l.z)).squareRoot()
            if d >= 0.05 { pts.append((q.0, 0, q.1)); arc.append(arc[arc.count - 1] + d) }
        }
        return (pts, arc)
    }()

    /// The point `s` metres along the canyon.
    public static func at(_ s: Float) -> PLWPoint {
        let (pts, arc) = line
        var i = 1
        while i < arc.count - 1 && arc[i] < s { i += 1 }
        let t = min(1, max(0, (s - arc[i - 1]) / max(arc[i] - arc[i - 1], 1e-4)))
        let a = pts[i - 1], b = pts[i]
        return (a.x + (b.x - a.x) * t, 0, a.z + (b.z - a.z) * t)
    }

    /// Metres along the canyon where it passes z = -54: the clearing, the page's one moment.
    public static var clearS: Float {
        let (pts, arc) = line
        return arc[pts.indices.min { abs(pts[$0].z + 54) < abs(pts[$1].z + 54) }!]
    }

    /// The canyon from `a` to `b` metres, every `step` metres (the guide light's walk).
    public static func walk(from a: Float, to b: Float, step: Float = 3) -> [PLWPoint] {
        stride(from: a, through: b, by: step).map { at($0) } + [at(b)]
    }
}

/// The layers of page 2 in numbers (spec S368 section 4.7). Offsets are (u, w) from a bay's centre on the centre line: u east (+x), w along +z (back toward the start).
public enum PLWLookLayers {
    /// Below ground: a hole in the floor east of the path, a ramp down it, a chamber under the east rock, two hidden doors in its side walls.
    public static let cellarDepth: Float = 4.5
    public static let holeU: (Float, Float) = (3, 11), holeW: (Float, Float) = (-3, 3)
    public static let chamberU: (Float, Float) = (11, 31), chamberW: (Float, Float) = (-6, 6)
    public static let hiddenDoorU: (north: Float, south: Float) = (18, 24)
    public static let hiddenLength: Float = 16, hiddenWidth: Float = 5, lookSeconds: Float = 2
    public static let seedBelow: (u: Float, w: Float) = (28, 0)
    public static let seedHidden: (u: Float, w: Float) = (18, 20)
    public static let alcove: (u: Float, w: Float) = (24, -20)
    public static var rampDegrees: Float { atan(cellarDepth / (holeU.1 - holeU.0)) * 180 / .pi }
    public static var chamberSize: (u: Float, w: Float) { (chamberU.1 - chamberU.0, chamberW.1 - chamberW.0) }
    /// Above ground: a ramp from the floor up the west side of the ledge bay to a ledge 6 m up, with three of his marks to look at.
    public static let ledgeHeight: Float = 6
    public static let rampFrom: (u: Float, w: Float) = (-1.5, 8.8), rampTo: (u: Float, w: Float) = (-6.2, 0), rampWidth: Float = 2.4
    public static let ledgeU: (Float, Float) = (-8, -4.4), ledgeW: (Float, Float) = (-6.2, 0.4)
    /// The three marks stand on the ledge's west edge, facing east, at these offsets along w; each needs `lookSeconds` of looking.
    public static let markW: [Float] = [-1.2, -3.1, -5.0]
    public static let seedLedge: (u: Float, w: Float) = (-5.8, -3.1)
    public static var rampRun: Float { ((rampTo.u - rampFrom.u) * (rampTo.u - rampFrom.u) + (rampTo.w - rampFrom.w) * (rampTo.w - rampFrom.w)).squareRoot() }
    public static var ledgeRampDegrees: Float { atan(ledgeHeight / rampRun) * 180 / .pi }
}
