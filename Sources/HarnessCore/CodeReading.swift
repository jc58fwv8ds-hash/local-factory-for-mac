import Foundation

/// A few lines of SwiftUI read apart into what a small rewrite may touch — sizes, spaces, greys — and the rest, which has to stay the
/// same to the letter (SmallRewrite). Nil for code that cannot be read this way: it is then not rewritten.
struct CodeReading {
    static let names = ["font", "foregroundStyle", "padding", "controlSize", "keyboardType", "formatted", "monospacedDigit"]

    struct Piece: Equatable {
        let name: String
        let argument: String
        /// Where it stood: the length of the rest up to there.
        let place: Int
    }

    /// The code without those pieces and without spaces that mean nothing.
    private(set) var rest = ""
    private(set) var pieces: [Piece] = []
    /// What a person reads there, and where it ends.
    private var texts: [(text: String, end: Int)] = []

    private var all: [Character]
    private var index = 0
    private var gap: Character?

    init?(_ code: String) {
        all = Array(code)
        guard scan(until: nil), index == all.count else { return nil }
    }

    private func at(_ place: Int) -> Character? { place < all.count ? all[place] : nil }

    private static func isName(_ character: Character?) -> Bool { character.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }

    /// Up to the closing sign of the bracket the reader stands in, or to the end of the lines.
    private mutating func scan(until close: Character?) -> Bool {
        var depth = 0
        while let character = at(index) {
            if character.isWhitespace {
                gap = character.isNewline || gap == "\n" ? "\n" : " "
                index += 1
            } else if character == "/", at(index + 1) == "/" {
                write("\n")
                while let next = at(index), !next.isNewline { rest.append(next); index += 1 }
                rest.append("\n")
            } else if character == "/", at(index + 1) == "*" {
                return false
            } else if character == "\"" {
                guard text() else { return false }
            } else if character == "#" {
                guard at(index + 1) != "\"" else { return false }
                write(character)
                index += 1
            } else if character == ".", let name = known(after: index + 1) {
                // `.foregroundColor(.secondary)` and `.foregroundStyle(.secondary)` are the same thing.
                gap = nil
                index += 1 + name.count
                guard let argument = bracket() else { return false }
                pieces.append(Piece(name: name == "foregroundColor" ? "foregroundStyle" : name, argument: argument, place: rest.count))
            } else if Self.isName(character) {
                let word = String(all[index...].prefix { Self.isName($0) })
                write(character)
                rest += word.dropFirst()
                index += word.count
                if ["VStack", "HStack", "LazyVStack", "LazyHStack"].contains(word), !stack() { return false }
            } else {
                if "([{".contains(character) { depth += 1 }
                if ")]}".contains(character) {
                    // Lines cut out of a file may close what was opened above them.
                    if depth == 0, close != nil { return character == close }
                    depth = max(0, depth - 1)
                }
                write(character)
                index += 1
            }
        }
        return close == nil
    }

    /// A space between two words, a new line between two statements; none where it means nothing.
    private mutating func write(_ character: Character) {
        if let gap, let last = rest.last, !"([{,\n".contains(last), !".)]},{\n".contains(character) {
            if gap == "\n" { rest.append("\n") } else if Self.isName(last), Self.isName(character) { rest.append(" ") }
        }
        gap = nil
        if character != "\n" { rest.append(character) }
    }

    private func known(after start: Int) -> String? {
        let word = String(all[min(start, all.count)...].prefix { Self.isName($0) })
        return (Self.names + ["foregroundColor"]).contains(word) && at(start + word.count) == "(" ? word : nil
    }

    /// The inside of the bracket that opens here, without spaces; the reader stands behind it afterwards.
    private mutating func bracket() -> String? {
        let start = index + 1
        var inside = CodeReading(inside: all, from: start)
        guard inside.scan(until: ")") else { return nil }
        index = inside.index + 1
        // Pieces inside a piece (a font with even digits) belong to it.
        return inside.pieces.isEmpty ? inside.rest : String(all[start..<inside.index].filter { !$0.isWhitespace })
    }

    private init(inside all: [Character], from start: Int) { (self.all, index) = (all, start) }

    /// `VStack`, `VStack()` and `VStack(spacing: 8)`: the space between is a piece, the rest of the bracket stays.
    private mutating func stack() -> Bool {
        var next = index
        while at(next)?.isWhitespace == true { next += 1 }
        guard at(next) == "(" else { return true }
        let place = rest.count
        index = next
        guard let argument = bracket() else { return false }
        let parts = SmallRewrite.groups(#"^(.*?,)?spacing:([^,]*)$"#, argument)
        if let parts { pieces.append(Piece(name: "spacing", argument: parts[1], place: place)) }
        let others = parts.map { String($0[0].dropLast()) } ?? argument
        if !others.isEmpty { rest += "(" + others + ")" }
        return true
    }

    private mutating func text() -> Bool {
        guard !(at(index + 1) == "\"" && at(index + 2) == "\"") else { return false }
        write("\"")
        index += 1
        var read = ""
        while let character = at(index), !character.isNewline {
            if character == "\\", at(index + 1) == "(" {
                rest += "\\("
                read += "…"
                index += 2
                guard scan(until: ")") else { return false }
                gap = nil
                rest += ")"
                index += 1
            } else if character == "\\" {
                rest += String(all[index..<min(index + 2, all.count)])
                index += 2
            } else {
                rest.append(character)
                index += 1
                if character == "\"" {
                    texts.append((read, rest.count))
                    return true
                }
                read.append(character)
            }
        }
        return false
    }

    // MARK: Around a piece

    /// The statement a piece belongs to.
    func statement(around place: Int) -> String {
        String(rest.prefix(place).reversed().prefix { $0 != "\n" }.reversed()) + rest.dropFirst(place).prefix { $0 != "\n" }
    }

    /// A number written into a text as an amount: 「…円」「¥…」.
    func isAmount(at place: Int) -> Bool {
        String(rest.dropFirst(place)).range(of: #"^\)(円|歩|ポイント|ドル)"#, options: .regularExpression) != nil
            || String(rest.prefix(place)).range(of: #"[¥￥]\\\([^()]*$"#, options: .regularExpression) != nil
    }

    /// The words of the part a piece stands at: those around it, or the nearest before it when nothing else begins or ends in between.
    func label(at place: Int) -> String? {
        let own = isAmount(at: place) ? texts.first { $0.end > place } : texts.last { $0.end <= place }
        guard let own, own.text.contains(where: { $0 != "…" && !$0.isWhitespace }) else { return nil }
        let between = rest.dropFirst(own.end).prefix(max(0, place - own.end))
        var depth = 0
        for character in between {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            if depth < 0 { return nil }
        }
        let other = #"\b(Text|Button|Label|TextField|Toggle|Image|Picker|Stepper|Slider)[({]"#
        return depth == 0 && String(between).range(of: other, options: .regularExpression) == nil ? own.text : nil
    }
}
