import XCTest
@testable import PLDevCore

/// The Fi Guide note reader (S368·c5a1). Made-up words only: the real note lives with the house, never in this repo.
final class FiGuideNoteTests: XCTestCase {
    private let sample = """
    ---
    status: active
    ---
    # Title
    Lead line.
    <!-- a note for the writer
         over two lines -->
    ## Money ops
    <!-- ops:start -->
    - [ ] Read the page || Yours || the plan || OI-1
    - [ ] No id here
    - [x] Ticked already || Yours || x || OI-2
    <!-- ops:end -->
    ## 1. First
    A line.
    1. Step one.
    - A bullet.
    | What | Year 5 |
    |---|---:|
    | Pot | $10 |
    After the table.
    ## 2. Second
    """

    func testLeadOpsAndChapters() {
        let note = FiGuideNote(text: sample)
        XCTAssertEqual(note.lead, ["Lead line."])
        XCTAssertEqual(note.ops, [FiGuideNote.Op(id: "OI-1", text: "Read the page", whose: "Yours", source: "the plan"),
                                  FiGuideNote.Op(id: "op-1", text: "No id here", whose: "", source: "")])
        XCTAssertEqual(note.chapters.map(\.title), ["1. First", "2. Second"])
        XCTAssertEqual(note.chapters[0].blocks, [.text("A line."), .step("1.", "Step one."), .bullet("A bullet."),
                                                 .table([["What", "Year 5"], ["Pot", "$10"]]), .text("After the table.")])
        XCTAssertTrue(note.chapters[1].blocks.isEmpty)
    }

    func testAnEmptyListAndAnEmptyNote() {
        let none = FiGuideNote(text: "## Money ops\nNothing waiting.\n## 1. Only\nText.")
        XCTAssertTrue(none.ops.isEmpty)
        XCTAssertEqual(none.chapters.count, 1)
        let empty = FiGuideNote(text: "")
        XCTAssertTrue(empty.lead.isEmpty && empty.ops.isEmpty && empty.chapters.isEmpty)
    }

    func testFrontMatterWithoutAnEndIsKeptAsText() {
        XCTAssertEqual(FiGuideNote(text: "---\nstill the lead").lead, ["---", "still the lead"])
    }
}
