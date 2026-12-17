import XCTest
@testable import PLDevCore

final class PLWAreaRulesTests: XCTestCase {
    func testThreeLivesThenTheAreaBeginsAgain() {
        var l = PLWLives()
        XCTAssertEqual(l.left, 3)
        XCTAssertEqual(l.lose(), .again(2))
        XCTAssertEqual(l.lose(), .again(1))
        XCTAssertEqual(l.lose(), .over)
        XCTAssertEqual(l.left, 0)
        XCTAssertEqual(PLWLives().left, 3)           // the new run
    }

    func testASeedGivesOneBackUpToFive() {
        var l = PLWLives()
        XCTAssertTrue(l.earn()); XCTAssertTrue(l.earn())
        XCTAssertEqual(l.left, 5)
        XCTAssertFalse(l.earn())
        XCTAssertEqual(l.left, 5)
        XCTAssertEqual(PLWLives(left: 99).left, 5)
        XCTAssertEqual(PLWLives(left: -1).left, 0)
    }

    func testOnlyPageOnePlaysWithLivesAndFallsFast() {
        XCTAssertTrue(PLWLives.plays(page: 1))
        XCTAssertFalse(PLWLives.plays(page: 2)); XCTAssertFalse(PLWLives.plays(page: nil))
        XCTAssertGreaterThan(PLWLives.fallY(page: 1), PLWLives.fallY(page: 2))
        XCTAssertLessThan(PLWLives.fallY(page: 1), -4.5)   // the cellar floor is 4.5 m down and must never count as a fall
        XCTAssertGreaterThan(PLWLives.fallY(page: 1), -PLWBirthRoute.tubeR, "the round tunnel's bottom (-6) is below the line, so a pit always counts")
    }

    func testTheMainRouteIsAboutOneHundredAndFiftyMetres() {
        let len = PLWBirthRoute.length(PLWBirthRoute.route)
        XCTAssertGreaterThan(len, 145); XCTAssertLessThan(len, 156)
        let r = PLWBirthRoute.route
        XCTAssertEqual(r.first!.z, 66, accuracy: 0.01); XCTAssertEqual(r.last!.z, -66, accuracy: 0.01)
        XCTAssertEqual(r.first!.x, 0, accuracy: 0.01); XCTAssertEqual(r.last!.x, 0, accuracy: 0.01)
        for i in 1..<r.count { XCTAssertGreaterThan(PLWBirthRoute.distance(r[i - 1], r[i]), 0.01, "a repeated point at \(i)") }
    }

    func testTheTunnelsStartAndEndStraight() {
        XCTAssertEqual(PLWBirthRoute.bend(0), 0, accuracy: 1e-5); XCTAssertEqual(PLWBirthRoute.bend(1), 0, accuracy: 1e-4)
        XCTAssertLessThan(abs(PLWBirthRoute.bend(0.02)), 0.05); XCTAssertLessThan(abs(PLWBirthRoute.bend(0.98)), 0.05)
        // the sideways lean stays gentle, so the 12 m wide tunnel keeps more than 4.5 m clear each side of a walker
        var worst: Float = 0
        let t = PLWBirthRoute.tube(side: 1)
        for i in 1..<t.count { worst = max(worst, abs(t[i].x - t[i - 1].x) / abs(t[i].z - t[i - 1].z)) }
        XCTAssertLessThan(PLWBirthRoute.tubeR / (1 + worst * worst).squareRoot(), 4.99)
        XCTAssertGreaterThan(PLWBirthRoute.tubeR / (1 + worst * worst).squareRoot(), 4.5)
    }

    func testTheHalfwayRestIsHalfwayAndBetweenTheTunnels() {
        let h = PLWBirthRoute.half
        XCTAssertLessThan(abs(h.point.z), PLWBirthRoute.caveR - 2, "the rest is inside the cave")
        XCTAssertTrue(abs(h.point.x) > 8 || h.point.z > 5 || h.point.z < -9, "the rest is not inside the statue's plinth")
        XCTAssertEqual(h.heading.x * h.heading.x + h.heading.z * h.heading.z, 1, accuracy: 0.001)
    }

    func testPitsAreJumpableAndFarFromTheEnds() {
        let reach: Float = 2 * (2 * 1.77 / 18).squareRoot() * 6        // air time times walking speed
        XCTAssertLessThan(PLWBirthRoute.pitLength, reach * 0.65)
        let tube = PLWBirthRoute.length(PLWBirthRoute.tube(side: 1))
        for (a, b) in PLWBirthRoute.pits {
            XCTAssertGreaterThan(a, 8, "a pit right at the cave mouth"); XCTAssertLessThan(b, tube - 8, "a pit right at the start")
        }
        XCTAssertGreaterThan(PLWBirthRoute.pitStarts[1] - PLWBirthRoute.pitStarts[0], PLWBirthRoute.pitLength + 6, "two pits need ground to land and run between")
    }

    func testPiecesKeepTheFloorAroundTheGaps() {
        let line: [PLWPoint] = (0...20).map { (0, 0, Float($0)) }      // 20 m straight
        let p = PLWBirthRoute.pieces(line, gaps: [(5, 8), (12, 15)])
        XCTAssertEqual(p.count, 3)
        XCTAssertEqual(p.reduce(0) { $0 + PLWBirthRoute.length($1) }, 20 - 3 - 3, accuracy: 0.01)
        XCTAssertEqual(p[0].last!.z, 5, accuracy: 0.001); XCTAssertEqual(p[1].first!.z, 8, accuracy: 0.001)
        XCTAssertEqual(p[2].first!.z, 15, accuracy: 0.001); XCTAssertEqual(p[2].last!.z, 20, accuracy: 0.001)
        XCTAssertEqual(PLWBirthRoute.pieces(line, gaps: []).count, 1)
        XCTAssertEqual(PLWBirthRoute.pieces(line, gaps: [(0, 3)]).first!.first!.z, 3, accuracy: 0.001)   // a gap at the start
        XCTAssertEqual(PLWBirthRoute.pieces(line, gaps: [(17, 25)]).first!.last!.z, 17, accuracy: 0.001)   // a gap past the end
    }

    func testAlongFindsTheMiddleOfAStraightLine() {
        let line: [PLWPoint] = [(0, 0, 0), (0, 0, -10), (10, 0, -10)]
        let m = PLWBirthRoute.along(line, 0.5)
        XCTAssertEqual(m.point.z, -10, accuracy: 0.001); XCTAssertEqual(m.point.x, 0, accuracy: 0.001)
        XCTAssertEqual(PLWBirthRoute.along(line, 1).point.x, 10, accuracy: 0.001)
        XCTAssertEqual(PLWBirthRoute.along(line, 0.25).heading.z, -1, accuracy: 0.001)
    }
}

final class PLWBirthLayersTests: XCTestCase {
    func testTheLayersFitTheSpec() {
        let L = PLWBirthLayers.self
        XCTAssertGreaterThanOrEqual(L.balconyHeight, 4); XCTAssertLessThanOrEqual(L.balconyHeight, 6)
        XCTAssertGreaterThanOrEqual(L.cellarDepth, 3); XCTAssertLessThanOrEqual(L.cellarDepth, 5)
        XCTAssertGreaterThanOrEqual(L.chamberSize.x, 20); XCTAssertGreaterThanOrEqual(L.chamberSize.z, 12)
        XCTAssertLessThan(L.rampDegrees, 35, "a gentle slope: the character controller allows 50")
    }

    func testTheCellarSitsClearOfTheRouteAndTheStatue() {
        let L = PLWBirthLayers.self
        for p in PLWBirthRoute.route where p.z < 14 && p.z > -14 { XCTAssertLessThan(p.x, L.holeX.0 - 1.5, "the route passes the hole at \(p)") }
        XCTAssertGreaterThan(L.holeX.0, 6.5 + 3, "clear of the plinth (6.5 m from its centre line)")
        // the top of the ramp, at the opening's near corner, is well inside the dome (the bottom runs under the wall, which starts at floor level)
        XCTAssertLessThan((L.holeX.0 * L.holeX.0 + L.holeZ.0 * L.holeZ.0).squareRoot(), PLWBirthRoute.caveR - 2)
        XCTAssertGreaterThan(L.holeZ.0, L.chamberZ.0); XCTAssertLessThan(L.holeZ.1, L.chamberZ.1)   // the ramp's sides are walled inside the chamber's depth
        XCTAssertGreaterThan(L.seedBelow.x, L.chamberX.0 + 5); XCTAssertLessThan(L.seedBelow.x, L.chamberX.1 - 2)
        XCTAssertEqual(L.seedBelow.y, -L.cellarDepth + 1.3, accuracy: 0.001)
    }

    func testTheCellarFloorIsNeverACountedFall() {
        XCTAssertGreaterThan(-PLWBirthLayers.cellarDepth - 0.5, PLWLives.fallY(page: 1), "the chamber floor and a jump down into it stay above the fall line")
    }

    func testTheHiddenTunnelsFitTheSpecAndHoldTheirFinds() {
        let L = PLWBirthLayers.self
        XCTAssertGreaterThanOrEqual(L.hiddenLength, 10); XCTAssertLessThanOrEqual(L.hiddenLength, 20)
        XCTAssertEqual(L.lookSeconds, 2)
        // the north tunnel leaves the chamber's north wall (z = 0) and holds the seed; the south one leaves its south wall (z = -12) and ends in the alcove
        XCTAssertGreaterThan(L.seedHidden.z, 0); XCTAssertLessThan(L.seedHidden.z, L.hiddenLength)
        XCTAssertEqual(L.seedHidden.x, L.hiddenDoorX.north, accuracy: 0.001)
        XCTAssertLessThan(L.alcove.z, L.chamberZ.0); XCTAssertGreaterThan(L.alcove.z, L.chamberZ.0 - L.hiddenLength)
        XCTAssertEqual(L.alcove.x, L.hiddenDoorX.south, accuracy: 0.001)
        // each door stays inside the chamber's east-west span with the width of the doorway to spare, and the two never share a doorway
        for x in [L.hiddenDoorX.north, L.hiddenDoorX.south] {
            XCTAssertGreaterThan(x - L.hiddenWidth / 2, L.chamberX.0 + 3); XCTAssertLessThan(x + L.hiddenWidth / 2, L.chamberX.1 - 2)
        }
        XCTAssertGreaterThan(abs(L.hiddenDoorX.south - L.hiddenDoorX.north), L.hiddenWidth)
    }
}
