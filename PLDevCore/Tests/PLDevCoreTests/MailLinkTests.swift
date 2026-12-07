import XCTest
@testable import PLDevCore

final class MailLinkTests: XCTestCase {
    func testDraftSurvivesItsOwnPunctuation() throws {
        let url = try XCTUnwrap(MailLink.url(to: "a+b@example.com", subject: "Re: hi", body: "Yes & no?\nSize M = 1"))
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.path, "a+b@example.com")
        XCTAssertEqual(c.queryItems?.map(\.name), ["subject", "body"])
        XCTAssertEqual(c.queryItems?.last?.value, "Yes & no?\nSize M = 1")
    }

    func testAnAddressCannotAddPeopleOrFields() {
        for bad in ["a@example.com?bcc=x@example.org", "a@example.com,x@example.org", "a@example.com%0Abcc:x", "nobody", "a b@example.com"] {
            XCTAssertNil(MailLink.url(to: bad, subject: "s", body: "b"), bad)
        }
    }

    func testANoticeLinkCarriesWhoToAnswer() {
        let link = DeepLink.section(id: "house", path: ["inbox"], query: ["reply": "a+b@example.com", "who": "Mo & Co"])
        XCTAssertEqual(DeepLink(url: link.url), link)
    }
}
