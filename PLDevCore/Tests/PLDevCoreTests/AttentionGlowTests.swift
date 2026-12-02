import XCTest
@testable import PLDevCore

/// The attention glow on the home tiles (S360·b7f2).
final class AttentionGlowTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testNoHistoryLeavesEveryTileBright() {
        let b = AttentionGlow.brightness(for: ["a", "b", "c"], scores: [:], now: t0)
        XCTAssertEqual(b, ["a": 1, "b": 1, "c": 1])
    }

    func testMostUsedBrightestLeastUsedAtTheFloor() {
        var s: [String: AttentionGlow.Score] = [:]
        for _ in 0..<5 { s = AttentionGlow.record("a", in: s, now: t0) }
        s = AttentionGlow.record("b", in: s, now: t0)
        let b = AttentionGlow.brightness(for: ["a", "b", "c"], scores: s, now: t0)
        XCTAssertEqual(b["a"], 1)
        XCTAssertEqual(b["c"]!, AttentionGlow.floor, accuracy: 1e-9)
        XCTAssertTrue(b["b"]! < 1 && b["b"]! > AttentionGlow.floor)
    }

    func testOldAttentionFades() {
        var s = AttentionGlow.record("old", in: [:], now: t0)
        s = AttentionGlow.record("old", in: s, now: t0)           // 2 opens long ago
        let later = t0.addingTimeInterval(60 * 86400)
        s = AttentionGlow.record("new", in: s, now: later)       // 1 open today
        let b = AttentionGlow.brightness(for: ["old", "new"], scores: s, now: later)
        XCTAssertEqual(b["new"], 1)                               // 2 x 0.97^60 = 0.32, under today's 1
        XCTAssertEqual(b["old"]!, AttentionGlow.floor, accuracy: 1e-9)
    }

    func testManyUnusedAppsAllSitAtTheFloor() {
        let ids = (0..<20).map { "app\($0)" }
        var s: [String: AttentionGlow.Score] = [:]
        for id in ids.prefix(3) { s = AttentionGlow.record(id, in: s, now: t0) }
        let b = AttentionGlow.brightness(for: ids, scores: s, now: t0)
        for id in ids.dropFirst(3) { XCTAssertEqual(b[id]!, AttentionGlow.floor, accuracy: 1e-9) }
    }

    func testTiesShareBrightness() {
        var s = AttentionGlow.record("a", in: [:], now: t0)
        s = AttentionGlow.record("b", in: s, now: t0)
        let b = AttentionGlow.brightness(for: ["a", "b", "c"], scores: s, now: t0)
        XCTAssertEqual(b["a"], b["b"])
        XCTAssertEqual(b["a"], 1)
    }
}
