import Foundation

// The Fi Guide note, split into what the screen draws (his ask 12-22). The note is plain markdown the house keeps and the app
// reads at run time; this code holds none of its words. No network and no screen here, so CI can test it.

/// One markdown note. Lines before the first "## " are the lead. The chapter named "Money ops" is the list of items waiting.
/// Every other "## " is a chapter of text, bullets, numbered steps and tables. Front matter and comments are left out.
public struct FiGuideNote: Sendable, Equatable {
    /// An item waiting, written as "- [ ] what || whose || where it lives || id".
    public struct Op: Sendable, Equatable, Identifiable {
        public let id: String
        public let text: String
        public let whose: String
        public let source: String
    }

    public enum Block: Sendable, Equatable {
        case text(String)
        case bullet(String)
        /// The number as written ("1.") and its line.
        case step(String, String)
        /// Rows of cells; the first row is the header.
        case table([[String]])
    }

    public struct Chapter: Sendable, Equatable, Identifiable {
        public let id: Int
        public let title: String
        public var blocks: [Block]
    }

    public static let opsTitle = "Money ops"
    public private(set) var lead: [String] = []
    public private(set) var ops: [Op] = []
    public private(set) var chapters: [Chapter] = []

    public init(text: String) {
        let visible = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
        var lines = visible.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeSubrange(0...end) }
        var inOps = false
        for line in lines where !line.isEmpty {
            if line.hasPrefix("## ") {
                let title = String(line.dropFirst(3))
                inOps = title == Self.opsTitle
                if !inOps { chapters.append(Chapter(id: chapters.count, title: title, blocks: [])) }
            } else if line.hasPrefix("# ") {
                continue
            } else if inOps {
                if let op = Self.op(line, fallbackID: "op-\(ops.count)") { ops.append(op) }
            } else if chapters.isEmpty {
                lead.append(line)
            } else {
                add(line)
            }
        }
    }

    /// A line that is not an unticked item ("Nothing waiting.", a ticked one) is no item.
    static func op(_ line: String, fallbackID: String) -> Op? {
        guard line.hasPrefix("- [ ] ") else { return nil }
        let parts = String(line.dropFirst(6)).components(separatedBy: " || ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let text = parts.first, !text.isEmpty else { return nil }
        return Op(id: parts.count > 3 && !parts[3].isEmpty ? parts[3] : fallbackID, text: text,
                  whose: parts.count > 1 ? parts[1] : "", source: parts.count > 2 ? parts[2] : "")
    }

    /// A table the screen turns into a calculator: its header reads "What-if | Each | Unit | Round" (the house writes it so).
    public static func isWhatIf(_ rows: [[String]]) -> Bool {
        guard let header = rows.first, header.count >= 4 else { return false }
        return header[1] == "Each" && header[3] == "Round"
    }

    /// The dollar figure in a cell ("$36.08", "1,200"), or nil when the cell holds none (a rate only he knows).
    public static func figure(_ cell: String) -> Double? {
        let digits = cell.filter { $0.isNumber || $0 == "." }
        guard let value = Double(digits), value.isFinite, value > 0 else { return nil }
        return value
    }

    /// How many of a thing an amount comes to: the amount divided by what one costs, rounded up ("up") or down.
    public static func whatIf(amount: Double, each: Double, round: String) -> Int? {
        guard amount.isFinite, each.isFinite, amount > 0, each > 0 else { return nil }
        let count = amount / each
        guard count < 1_000_000_000 else { return nil }
        // A hair off a whole number is float noise ($100 at $0.10 is 1000, not 1001).
        let near = count.rounded()
        if abs(count - near) < 1e-9 { return Int(near) }
        return Int(count.rounded(round.lowercased() == "up" ? .up : .down))
    }

    private mutating func add(_ line: String) {
        let last = chapters.count - 1
        if line.hasPrefix("|") {
            var cells = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.first == "" { cells.removeFirst() }
            if cells.last == "" { cells.removeLast() }
            let isRule = !cells.isEmpty && cells.allSatisfy { cell in !cell.isEmpty && cell.allSatisfy { mark in mark == "-" || mark == ":" } }
            if isRule { return }
            if case .table(let rows)? = chapters[last].blocks.last {
                chapters[last].blocks[chapters[last].blocks.count - 1] = .table(rows + [cells])
            } else {
                chapters[last].blocks.append(.table([cells]))
            }
        } else if line.hasPrefix("- ") {
            chapters[last].blocks.append(.bullet(String(line.dropFirst(2))))
        } else if let number = line.range(of: "^[0-9]+\\. ", options: .regularExpression) {
            chapters[last].blocks.append(.step(String(line[..<number.upperBound]).trimmingCharacters(in: .whitespaces), String(line[number.upperBound...])))
        } else {
            chapters[last].blocks.append(.text(line))
        }
    }
}
