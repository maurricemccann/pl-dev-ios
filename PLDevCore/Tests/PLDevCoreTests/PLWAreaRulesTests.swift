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

    func testEveryPagePlaysWithLivesAndTheTunnelsFallFast() {
        XCTAssertTrue(PLWLives.plays(page: 1)); XCTAssertTrue(PLWLives.plays(page: 2))
        XCTAssertTrue(PLWLives.plays(page: 11)); XCTAssertFalse(PLWLives.plays(page: nil)); XCTAssertFalse(PLWLives.plays(page: 12))
        XCTAssertGreaterThan(PLWLives.fallY(page: 1), PLWLives.fallY(page: 3))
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

final class PLWLookRouteTests: XCTestCase {
    func testTheMainRouteIsAboutOneHundredAndFiftyMetres() {
        XCTAssertGreaterThan(PLWLookRoute.routeLength, 145); XCTAssertLessThan(PLWLookRoute.routeLength, 156)
        XCTAssertGreaterThan(PLWLookRoute.line.arc.last!, PLWLookRoute.canyon + 2, "the curve runs past the exit arch")
        XCTAssertGreaterThan(PLWLookRoute.clearS, 54); XCTAssertLessThan(PLWLookRoute.clearS, 59)
        for i in 1..<PLWLookRoute.line.pts.count { XCTAssertGreaterThan(PLWBirthRoute.distance(PLWLookRoute.line.pts[i - 1], PLWLookRoute.line.pts[i]), 0.04) }
    }

    func testTheCanyonArrivesAtTheArchStraight() {
        let end = PLWLookRoute.at(PLWLookRoute.canyon), back = PLWLookRoute.at(PLWLookRoute.canyon - 10)
        XCTAssertEqual(end.x, back.x, accuracy: 0.05, "the exit wall is a plane across -Z")
        XCTAssertEqual(PLWLookRoute.at(0).x, 0, accuracy: 0.001); XCTAssertEqual(PLWLookRoute.at(0).z, 0, accuracy: 0.001)
    }

    func testTheBaysClearingAndRestKeepApart() {
        let R = PLWLookRoute.self, c = R.clearS
        XCTAssertGreaterThan(R.cellarS - R.bayR, c + R.clearingR + 8, "the clearing and the cellar bay need gorge between them")
        XCTAssertGreaterThan(R.ledgeS - R.ledgeBayR, R.cellarS + R.bayR)
        XCTAssertLessThan(R.ledgeS + R.ledgeBayR, R.canyon - 6, "the ledge bay ends before the arch narrows")
        XCTAssertGreaterThan(R.restS, c + R.clearingR); XCTAssertLessThan(R.restS, R.cellarS - R.bayR, "the rest is in the gorge, not in a bay")
        XCTAssertEqual(R.restS, 75, accuracy: 0.01)
    }

    func testPitsAreJumpableAndKeepClearOfEverythingElse() {
        let R = PLWLookRoute.self, reach: Float = 2 * (2 * 1.77 / 18).squareRoot() * 6
        var prev: Float = 0
        for (a, b) in R.pits {
            XCTAssertLessThan(b - a, reach * 0.65)
            XCTAssertGreaterThan(a, prev + 6, "ground to land and run between pits"); prev = b
            XCTAssertGreaterThan(a, 12); XCTAssertLessThan(b, R.canyon - 12)
            XCTAssertFalse(a < R.clearS + R.clearingR + 1 && b > R.clearS - R.clearingR - 1, "a pit in the clearing")
            XCTAssertFalse(a < R.cellarS + R.bayR + 1 && b > R.cellarS - R.bayR - 1, "a pit in the cellar bay")
            XCTAssertFalse(a < R.ledgeS + R.ledgeBayR + 1 && b > R.ledgeS - R.ledgeBayR - 1, "a pit in the ledge bay")
            XCTAssertFalse(a < R.restS + 3 && b > R.restS - 3, "a pit on the rest")
        }
        XCTAssertTrue(R.pits.contains { $0.0 > R.restS }, "one pit after the rest so the bot can drill a life loss")
    }
}

final class PLWLookLayersTests: XCTestCase {
    func testTheLayersFitTheSpec() {
        let L = PLWLookLayers.self
        XCTAssertGreaterThanOrEqual(L.ledgeHeight, 4); XCTAssertLessThanOrEqual(L.ledgeHeight, 6)
        XCTAssertGreaterThanOrEqual(L.cellarDepth, 3); XCTAssertLessThanOrEqual(L.cellarDepth, 5)
        XCTAssertGreaterThanOrEqual(L.chamberSize.u, 20); XCTAssertGreaterThanOrEqual(L.chamberSize.w, 12)
        XCTAssertLessThan(L.rampDegrees, 35); XCTAssertLessThan(L.ledgeRampDegrees, 35)
        XCTAssertGreaterThan(-L.cellarDepth - 0.5, PLWLives.fallY(page: 2), "the chamber floor never counts as a fall")
    }

    func testTheCellarLeavesThePathAndKeepsItsFindsInside() {
        let L = PLWLookLayers.self
        XCTAssertGreaterThan(L.holeU.0, 2.25 + 0.5, "the hole starts clear of the 4.5 m path")
        XCTAssertGreaterThan(L.holeW.0, L.chamberW.0); XCTAssertLessThan(L.holeW.1, L.chamberW.1)
        XCTAssertGreaterThan(L.seedBelow.u, L.chamberU.0 + 5); XCTAssertLessThan(L.seedBelow.u, L.chamberU.1 - 2)
        XCTAssertGreaterThanOrEqual(L.hiddenLength, 10); XCTAssertLessThanOrEqual(L.hiddenLength, 20); XCTAssertEqual(L.lookSeconds, 2)
        XCTAssertGreaterThan(L.seedHidden.w, L.chamberW.1); XCTAssertLessThan(L.seedHidden.w, L.chamberW.1 + L.hiddenLength)
        XCTAssertLessThan(L.alcove.w, L.chamberW.0); XCTAssertGreaterThan(L.alcove.w, L.chamberW.0 - L.hiddenLength)
        XCTAssertEqual(L.seedHidden.u, L.hiddenDoorU.north, accuracy: 0.001); XCTAssertEqual(L.alcove.u, L.hiddenDoorU.south, accuracy: 0.001)
        for u in [L.hiddenDoorU.north, L.hiddenDoorU.south] { XCTAssertGreaterThan(u - L.hiddenWidth / 2, L.chamberU.0 + 3); XCTAssertLessThan(u + L.hiddenWidth / 2, L.chamberU.1 - 2) }
        XCTAssertGreaterThan(abs(L.hiddenDoorU.south - L.hiddenDoorU.north), L.hiddenWidth)
    }

    func testTheLedgeStaysInsideItsBayAndTheMarksOnTheLedge() {
        let L = PLWLookLayers.self, inside = PLWLookRoute.ledgeBayR - 0.6
        func r(_ u: Float, _ w: Float) -> Float { (u * u + w * w).squareRoot() }
        XCTAssertLessThan(r(L.rampFrom.u, L.rampFrom.w) + L.rampWidth / 2, inside)
        for u in [L.ledgeU.0, L.ledgeU.1] { for w in [L.ledgeW.0, L.ledgeW.1] { XCTAssertLessThan(r(u, w), inside, "a ledge corner pokes through the wall") } }
        for w in L.markW { XCTAssertGreaterThan(w, L.ledgeW.0); XCTAssertLessThan(w, L.ledgeW.1) }
        XCTAssertGreaterThan(L.markW[0] - L.markW[1], 1.5, "marks far enough apart to look at one at a time")
        XCTAssertGreaterThan(L.seedLedge.u, L.ledgeU.0); XCTAssertLessThan(L.seedLedge.u, L.ledgeU.1)
        XCTAssertEqual(L.rampTo.u, (L.ledgeU.0 + L.ledgeU.1) / 2, accuracy: 0.8, "the ramp lands on the ledge")
    }
}

final class PLWBirthPlayTests: XCTestCase {
    func testBellsNeedTheOrderAndAWrongOneStartsAgain() {
        var b = PLWBells()
        XCTAssertEqual(b.step(PLWBirthPlay.bellOrder[0]), .right)
        XCTAssertEqual(b.step(PLWBirthPlay.bellOrder[0]), .wrong)
        XCTAssertEqual(b.expected, PLWBirthPlay.bellOrder[0])
        var last = PLWBells.Hit.right
        for i in PLWBirthPlay.bellOrder { last = b.step(i) }
        XCTAssertEqual(last, .done)
        XCTAssertEqual(Set(PLWBirthPlay.bellOrder), Set(PLWBirthPlay.bells.indices))
    }

    func testThePushRollsTheSphereAheadAndOnlyWhenClose() {
        let far = PLWPush.sphere((0, 0), player: (0, 3)); XCTAssertEqual(far.z, 0)
        let near = PLWPush.sphere((0, 0), player: (0, 0.5)); XCTAssertEqual(near.z, -0.45, accuracy: 0.001)
        // walking the straight line from the start to the mark carries the sphere onto it
        var s = PLWBirthPlay.sphereStart, z = PLWBirthPlay.sphereStart.z + 4
        while z > PLWBirthPlay.pushEnd.z { z -= 0.1; s = PLWPush.sphere(s, player: (PLWBirthPlay.sphereStart.x, z)) }
        let m = PLWBirthPlay.pushMark, e = ((s.x - m.x) * (s.x - m.x) + (s.z - m.z) * (s.z - m.z)).squareRoot()
        XCTAssertLessThan(e, PLWBirthPlay.pushDone)
    }

    func testTheLightLeadsThroughTheFourInOrderAndThenStops() {
        var done = Set<String>()
        for m in PLWBirthPlay.marks { XCTAssertEqual(PLWBirthPlay.next(marks: done), m); done.insert(m) }
        XCTAssertNil(PLWBirthPlay.next(marks: done))
    }

    func testEveryPlayPlaceIsOnTheCaveFloorClearOfTheStatueAndTheRoute() {
        let P = PLWBirthPlay.self
        func inCave(_ p: (x: Float, z: Float)) -> Bool { p.x * p.x + p.z * p.z < 19 * 19 }
        func onStatue(_ p: (x: Float, z: Float)) -> Bool { abs(p.x) < 7.5 && p.z > -7.5 && p.z < 3.5 }
        var spots = P.bells.map { (x: $0.x, z: $0.z) }
        spots += [P.catchAt, P.sphereStart, P.pushMark, P.pushEnd, P.being]
        for p in spots { XCTAssertTrue(inCave(p), "\(p) outside the floor"); XCTAssertFalse(onStatue(p), "\(p) on the statue") }
        for i in P.bells.indices { for j in P.bells.indices where j > i {
            let a = P.bells[i], b = P.bells[j]
            XCTAssertGreaterThan(((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot(), 2 * P.bellReach, "bells overlap")
        } }
        // the hidden tunnel's friend stays inside the north tunnel (x = 30), short of its seed
        XCTAssertEqual(P.friend.x, PLWBirthLayers.hiddenDoorX.north); XCTAssertLessThan(P.friend.z, PLWBirthLayers.seedHidden.z)
        XCTAssertGreaterThan(P.friend.z, PLWBirthLayers.chamberZ.1)
    }
}

final class PLWPackDealTests: XCTestCase {
    func testAnOfflinePackOpensOnThePlateOfItsPage() {
        XCTAssertEqual(PLWPackDeal.page(key: "plw-p1-3"), 1); XCTAssertEqual(PLWPackDeal.page(key: "plw-p11-0"), 11)
        XCTAssertEqual(PLWPackDeal.plateName(page: 1), "plw-plate-01"); XCTAssertEqual(PLWPackDeal.plateName(page: 11), "plw-plate-11")
        for bad in ["gold-1", "plw-p12-1", "plw-p0-1", "plw-px-1", "plw-p1", ""] { XCTAssertNil(PLWPackDeal.page(key: bad), bad) }
        for k in PLWBirthPlay.packKeys { XCTAssertEqual(PLWPackDeal.page(key: k), 1) }
        XCTAssertEqual(PLWBirthPlay.packMarks, PLWBirthPlay.packKeys.map { "pack:" + $0 })
    }
}
