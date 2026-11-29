import SwiftUI

/// Lesson code in the house terminal's look (his pick 11-29 "Code boxes in house look"): JetBrains Mono on the ground,
/// coloured like his terminal, nano and bat: keywords gold, built-ins and new names bright gold, strings green,
/// numbers violet, notes (#) dim, the rest cream. Same Design Kit hues as ProgTerminal's palette.
enum ProgSyntax {
    static let ground = Color(red: 14 / 255, green: 12 / 255, blue: 8 / 255)
    private static let cream = Color(red: 239 / 255, green: 233 / 255, blue: 220 / 255)
    private static let gold = Color(red: 201 / 255, green: 168 / 255, blue: 76 / 255)
    private static let bright = Color(red: 231 / 255, green: 207 / 255, blue: 134 / 255)
    private static let green = Color(red: 79 / 255, green: 191 / 255, blue: 120 / 255)
    private static let violet = Color(red: 184 / 255, green: 169 / 255, blue: 234 / 255)
    private static let dim = Color(red: 138 / 255, green: 129 / 255, blue: 112 / 255)

    static func font(_ size: CGFloat = 15) -> Font { .custom("JetBrainsMono-Regular", size: size, relativeTo: .callout) }

    private static let keywords: Set<String> = ["def", "class", "return", "if", "elif", "else", "for", "while", "in", "import", "from",
        "as", "with", "try", "except", "finally", "pass", "break", "continue", "and", "or", "not", "is", "None", "True", "False",
        "lambda", "yield", "global", "export", "alias", "source", "setopt", "then", "fi", "do", "done", "echo", "cd", "sudo"]
    private static let builtins: Set<String> = ["print", "range", "len", "int", "float", "str", "list", "dict", "set", "open", "min",
        "max", "abs", "round", "enumerate", "zip", "sorted", "input", "math", "random", "os", "self"]

    /// One pass over the code, left to right. Quotes and # notes run to their end; a word after def or class is a new name.
    static func styled(_ code: String) -> AttributedString {
        var out = AttributedString()
        let c = Array(code)
        var i = 0
        var nameNext = false
        func add(_ s: String, _ colour: Color) {
            var a = AttributedString(s); a.foregroundColor = colour; out += a
        }
        while i < c.count {
            let ch = c[i]
            if ch == "\"" || ch == "'" {
                var j = i + 1
                while j < c.count, c[j] != ch, c[j] != "\n" { j += c[j] == "\\" ? 2 : 1 }
                j = min(j + 1, c.count)
                add(String(c[i..<j]), green); i = j
            } else if ch == "#" {
                var j = i
                while j < c.count, c[j] != "\n" { j += 1 }
                add(String(c[i..<j]), dim); i = j
            } else if ch.isNumber {
                var j = i
                while j < c.count, c[j].isNumber || c[j] == "." { j += 1 }
                add(String(c[i..<j]), violet); i = j
            } else if ch.isLetter || ch == "_" {
                var j = i
                while j < c.count, c[j].isLetter || c[j].isNumber || c[j] == "_" { j += 1 }
                let w = String(c[i..<j])
                if nameNext { add(w, bright); nameNext = false }
                else if keywords.contains(w) { add(w, gold); nameNext = (w == "def" || w == "class") }
                else if builtins.contains(w) { add(w, bright) }
                else { add(w, cream) }
                i = j
            } else {
                add(String(ch), cream); i += 1
            }
        }
        return out
    }
}
