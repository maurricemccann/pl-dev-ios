import XCTest
@testable import PLDevCore

/// Psyclaupse on the phone follows the PC app's rules (S368·c5a1).
final class PsyLogicTests: XCTestCase {
    private func events(_ s: String) -> [PsyEvent] { PsyEvent.parse(Data("{\"events\":[\(s)]}".utf8)) ?? [] }

    func testKeysAreRemovedAndHashesStay() {
        let fake = "sk-" + String(repeating: "a1", count: 20)
        let r = PsyLogic.scrub("use \(fake), then commit 754c49d and slug 2f126df6-4698-49d4-9ce9-643c323a32e9")
        XCTAssertEqual(r.removed, 1)
        XCTAssertEqual(r.text, "use [secret removed], then commit 754c49d and slug 2f126df6-4698-49d4-9ce9-643c323a32e9")
        XCTAssertEqual(PsyLogic.scrub("key=\(fake)\nnext").text, "key=[secret removed]\nnext")
        XCTAssertEqual(PsyLogic.scrub("gh" + "p_" + String(repeating: "Zk7", count: 12)).removed, 1)
        XCTAssertEqual(PsyLogic.scrub("open the board").removed, 0)
    }

    func testAnsweredQuestionsAreNotOpen() {
        let e = events(#"{"sequenceNum":1,"requestId":"a","isBlockingControl":true,"permissionRequest":{}},"#
            + #"{"sequenceNum":2,"requestId":"b","isBlockingControl":true,"permissionRequest":{}},"#
            + #"{"sequenceNum":3,"type":"permission_answered","requestId":"a"}"#)
        XCTAssertEqual(PsyLogic.openAsks(e), 1)
    }

    func testRepliesAndTurnEndOnlyCountAfterHisAsk() {
        let e = events(#"{"sequenceNum":1,"role":"assistant","text":"old","isTurnEnd":true},{"sequenceNum":"2","role":"user","text":"hi"},"#
            + #"{"sequenceNum":3,"role":"assistant","text":" new "}"#)
        XCTAssertEqual(PsyLogic.replies(e, after: 2).map(\.text), ["new"])
        XCTAssertFalse(PsyLogic.turnEnded(e, after: 2))
        XCTAssertTrue(PsyLogic.turnEnded(e, after: 0))
        XCTAssertNil(PsyEvent.parse(Data("no".utf8)))
    }

    func testMoodOrder() {
        func m(_ c: Bool = true, asks: Int = 0, l: Bool = false, s: Bool = false, w: Bool = false, f: Bool = false, d: Bool = false) -> PsyMood {
            PsyLogic.mood(connected: c, asks: asks, listening: l, speaking: s, waiting: w, failed: f, justDone: d)
        }
        XCTAssertEqual(m(false, asks: 1), .down)
        XCTAssertEqual(m(asks: 1, w: true), .ask)      // a question never hides as thinking
        XCTAssertEqual(m(s: true, w: true), .speak)
        XCTAssertEqual(m(w: true), .think)
        XCTAssertEqual(m(d: true), .done)
        XCTAssertEqual(m(), .idle)
    }
}
