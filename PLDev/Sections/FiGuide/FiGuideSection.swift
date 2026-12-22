import SwiftUI
import UserNotifications

/// Fi Guide (his ask 12-22: "a guide, a new app", and the place "any money ops can go"). One note the house keeps, read through
/// the board: the items waiting on him first, then the guide's chapters. This file is a reader and holds none of the guide's
/// words, so the guide changes without a new build and nothing of his is in this code. The reading rules are `FiGuideNote`.
@MainActor enum FiGuideSection: PLSection {
    static let manifest = SectionManifest(id: "figuide", title: "Fi Guide", symbol: "dollarsign.circle", needsKeys: [], needsOrigins: ["board"])
    static let noteName = "FI-GUIDE.md"

    static func makeRoot(model: AppModel) -> AnyView { AnyView(FiGuideView(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    /// One list: `pldev://section/figuide` opens it, nothing deeper to open by link.
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    /// No badge: a count of money items on Home would read as a debt.
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }

    /// The note, kept for offline by the shared layer (a read with no network answers with the saved copy and the shell says so).
    static func read(model: AppModel) async throws -> FiGuideNote {
        guard let http = model.http else { throw PlainError(message: "The board is not in your config.") }
        let data = try await http.send(RequestPlan(origin: "board", path: "api/note", query: ["f": noteName]), timeout: 15)
        guard let text = String(data: data, encoding: .utf8) else { throw PlainError(message: "The guide came back unreadable.") }
        return FiGuideNote(text: text)
    }

    /// Inline markdown only (bold, links, code), so a line that names its source is a link he can tap.
    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

struct FiGuideView: View {
    let model: AppModel
    @State private var result: String?
    /// shortcut: kept only while the room is open, so a second swipe after leaving sends a second line; store it if that happens.
    @State private var told: Set<String> = []
    @State private var sentTick = 0

    var body: some View {
        Loaded(load: { try await FiGuideSection.read(model: model) }) { note, _ in
            if note.ops.isEmpty && note.chapters.isEmpty {
                EmptyNote(symbol: "doc.text", title: "No guide yet", detail: "The house has not written this note. Pull down to look again.")
            } else {
                list(note)
            }
        }
        .plScreenTitle(FiGuideSection.manifest.title)
        .sensoryFeedback(PLHaptic.commit, trigger: sentTick)
    }

    private func list(_ note: FiGuideNote) -> some View {
        List {
            if !note.lead.isEmpty {
                Section {
                    ForEach(Array(note.lead.enumerated()), id: \.offset) { _, line in
                        Text(FiGuideSection.inline(line)).plFont(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                if note.ops.isEmpty {
                    Text("Nothing waiting.").plFont(.body).foregroundStyle(.secondary)
                } else {
                    ForEach(note.ops) { op in opRow(op) }
                }
                ResultLine(text: result)
            } header: {
                Text(FiGuideNote.opsTitle).plFont(.footnote)
            } footer: {
                if !note.ops.isEmpty {
                    Text("Swipe left on a row when it is done. The session checks it and takes it off the list.").plFont(.footnote)
                }
            }
            if !note.chapters.isEmpty {
                Section {
                    ForEach(note.chapters) { chapter in
                        NavigationLink { FiChapterView(chapter: chapter) } label: { Text(chapter.title).plFont(.body) }
                    }
                } header: {
                    Text("The guide").plFont(.footnote)
                }
            }
        }
    }

    private func opRow(_ op: FiGuideNote.Op) -> some View {
        VStack(alignment: .leading, spacing: PLSpace.tight) {
            Text(FiGuideSection.inline(op.text)).plFont(.body)
            Text([op.whose, op.source].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")).plFont(.footnote).foregroundStyle(.secondary)
            if told.contains(op.id) {
                NoteLine(symbol: "paperplane", tint: PLTone.quiet, text: "Sent. It stays here until the session takes it off.")
            }
        }
        .padding(.vertical, PLSpace.hair)
        .swipeActions(edge: .trailing) {
            Button("Done") { Task { await tell(op) } }.tint(PLTone.accent)
        }
        .accessibilityAction(named: "Done") { Task { await tell(op) } }
    }

    /// One line to the session inbox. The list itself is changed by the session, so the strike keeps its proof.
    private func tell(_ op: FiGuideNote.Op) async {
        guard !told.contains(op.id) else { return }
        guard let http = model.http else { result = "Not sent: the board is not in your config."; return }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["text": "Fi Guide, he marked this done: \(op.id) \(op.text)", "context": "PL DEV Fi Guide"])
            let data = try await http.send(RequestPlan(origin: "board", method: "POST", path: "api/for-claude",
                                                       headers: ["content-type": "application/json"], body: body), idempotent: false)
            if let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any], (answer["ok"] as? Bool) == false {
                result = "Not sent: the board could not write it."
                return
            }
            told.insert(op.id)
            sentTick += 1
            result = "Sent to the session."
        } catch {
            result = "Not sent: \(plainSentence(error))"
        }
    }
}

/// One chapter: its lines, bullets, steps and tables, in the order the note has them.
struct FiChapterView: View {
    let chapter: FiGuideNote.Chapter

    var body: some View {
        List {
            if chapter.blocks.isEmpty {
                Text("Nothing in this chapter yet.").plFont(.body).foregroundStyle(.secondary)
            }
            ForEach(Array(chapter.blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let line): Text(FiGuideSection.inline(line)).plFont(.body).plReading()
                case .bullet(let line): marked("\u{2022}", line)
                case .step(let number, let line): marked(number, line)
                case .table(let rows): table(rows)
                }
            }
        }
        .plGround()
        .plScreenTitle(chapter.title)
    }

    private func marked(_ mark: String, _ line: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PLSpace.gap) {
            Text(mark).plFont(.body).monospacedDigit().foregroundStyle(.secondary)
            Text(FiGuideSection.inline(line)).plFont(.body).plReading()
        }
    }

    /// The first column is the label and reads from the left; every other column is a figure and lines up on the right.
    private func table(_ rows: [[String]]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: PLSpace.gap, verticalSpacing: PLSpace.gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        let words = Text(FiGuideSection.inline(cell))
                            .plFont(rowIndex == 0 ? .caption : .footnote, emphasized: rowIndex == 0)
                            .monospacedDigit()
                            .foregroundStyle(rowIndex == 0 ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
                        if column == 0 {
                            words.frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            words.multilineTextAlignment(.trailing).gridColumnAlignment(.trailing)
                        }
                    }
                }
                if rowIndex == 0 { Divider() }
            }
        }
        .padding(.vertical, PLSpace.tight)
    }
}
