import Foundation

// Page 1's play loop (S368 design, phase 1): the numbers and the small rules of the three mini-games, the fetch and the protect. Pure, so the tests run on Linux.
// Metres, page 1's local frame, -Z forward (see `PLWBirthRoute`). Marks are what the save keeps, in the order the light leads.

public enum PLWBirthPlay {
    /// The five steps (four asks) the light leads through before the well, in turn. A mark is set when each is done; nothing is locked, the well works at any time.
    public static let marks = ["p1.bells", "p1.catch", "p1.push", "p1.fetchgot", "p1.fetch"]
    public static func next(marks done: Set<String>) -> String? { marks.first { !done.contains($0) } }

    /// Ring the bells: four bells in an arc on the cave floor, stepped in this order (indices into `bells`).
    public static let bells: [(x: Float, z: Float)] = [(-3.5, 15.5), (-6.5, 13), (-8.5, 10), (-9.2, 6.5)]
    public static let bellOrder = [0, 1, 2, 3]
    public static let bellReach: Float = 1.0

    /// Catch the falling: seeds drop from a hanging root and are caught by standing under them. Four of six keep.
    public static let catchAt: (x: Float, z: Float) = (9, 14.5)
    public static let catchOffsets: [(x: Float, z: Float)] = [(0, 0), (0.4, 0.2), (-0.3, 0.3), (0.2, -0.4), (-0.4, -0.1), (0.1, 0.1)]
    public static let catchNeeded = 4, catchRadius: Float = 1.6, dropHeight: Float = 8

    /// Push to the mark: a sphere rolls ahead of him onto a ring on the floor by the well.
    public static let sphereStart: (x: Float, z: Float) = (4.5, 13), pushMark: (x: Float, z: Float) = (4.5, 7.4), pushEnd: (x: Float, z: Float) = (4.5, 8.0)
    public static let pushReach: Float = 0.95, pushDone: Float = 0.7

    /// The fetch: the small one waits at the foot of the west ramp and asks for the sphere that lies on the balcony.
    public static let being: (x: Float, z: Float) = (-14, 9)
    public static let fetchReach: Float = 1.6

    /// The protect: a friend in the hidden north tunnel stands under a drip. Shelter it for this long and it leaves a pack behind.
    public static let friend: (x: Float, y: Float, z: Float) = (30, -4.5, 9)
    public static let shelterSeconds: Float = 5, shelterReach: Float = 1.4
    public static let packKey = "plw-p1-3", packMark = "pack:plw-p1-3"
    /// A second pack, won on the route by pushing the sphere onto its ring.
    public static let pushPackKey = "plw-p1-4", pushPackMark = "pack:plw-p1-4"
    public static let packMarks = [packMark, pushPackMark], packKeys = [packKey, pushPackKey]
}

/// Which bell is stepped next. A wrong bell starts the row again.
public struct PLWBells: Equatable, Sendable {
    public enum Hit: Equatable, Sendable { case right, wrong, done }
    public private(set) var next = 0
    public init() {}
    public mutating func step(_ bell: Int) -> Hit {
        guard bell == PLWBirthPlay.bellOrder[next] else { next = 0; return .wrong }
        next += 1
        if next == PLWBirthPlay.bellOrder.count { next = 0; return .done }
        return .right
    }
    public var expected: Int { PLWBirthPlay.bellOrder[next] }
}

public enum PLWPush {
    /// Where the sphere sits after a step: a sphere closer than `reach` is pushed out along the line from him to it, so it rolls ahead of him.
    public static func sphere(_ s: (x: Float, z: Float), player p: (x: Float, z: Float), reach: Float = PLWBirthPlay.pushReach) -> (x: Float, z: Float) {
        let dx = s.x - p.x, dz = s.z - p.z, d = (dx * dx + dz * dz).squareRoot()
        guard d < reach, d > 0.0001 else { return s }
        return (p.x + dx / d * reach, p.z + dz / d * reach)
    }
}

/// A pack opened with no signal opens on his book plate for the key's page ("plw-p6-1" is page 6, plate "plw-plate-06").
public enum PLWPackDeal {
    public static func page(key: String) -> Int? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, parts[0] == "plw", parts[1].hasPrefix("p"), let n = Int(parts[1].dropFirst()), (1...11).contains(n) else { return nil }
        return n
    }
    public static func plateName(page: Int) -> String { page < 10 ? "plw-plate-0\(page)" : "plw-plate-\(page)" }
}
