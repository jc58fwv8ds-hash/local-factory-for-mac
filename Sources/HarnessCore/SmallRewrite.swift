import Foundation

/// A change of a few lines that anybody can take without being asked: only sizes, spaces and pale greys, only towards easier to read and
/// to press (2026-12-24: 「いい感じに直して」 was planned as a new app; 7 files and 223 lines changed, the delete button and the stored plants
/// were gone, and the chat said only 「できました」). The model proposes the lines; what they change is read here, and anything that is not
/// on this list is refused, whatever the model says about it.
public struct SmallRewrite: Equatable, Sendable {
    public let path: String
    /// Whole lines of the file as it is, and what stands there afterwards.
    public let before: [String]
    public let after: [String]
    /// What it does, in a person's words.
    public let changes: [String]

    public var changedLines: Int { after.difference(from: before).count }

    /// The proposed lines as a change of this file; nil when they do not stand there once, or change anything not on the list.
    static func accepted(path: String, before: String, after: String, in file: String) -> SmallRewrite? {
        let lines = file.components(separatedBy: "\n"), after = ReplaceEdit.trimmedEdges(after.components(separatedBy: "\n"))
        let search = ReplaceEdit.trimmedEdges(before.components(separatedBy: "\n"))
        guard !search.isEmpty, search.count <= 24, after.count <= 32, let range = ReplaceEdit.place(search, in: lines)?.range else { return nil }
        let own = Array(lines[range]), new = indented(after, like: own)
        guard let old = CodeReading(own.joined(separator: "\n")), let now = CodeReading(new.joined(separator: "\n")), old.rest == now.rest,
              let changes = changes(from: old, to: now, file: file), !changes.isEmpty else { return nil }
        let rewrite = SmallRewrite(path: path, before: own, after: new, changes: changes)
        // It has to be possible to take it back later from the file alone.
        guard let written = rewrite.applied(to: file), written != file, rewrite.undone(in: written) == file else { return nil }
        return rewrite
    }

    /// Nil as well when it stands there already: an added line leaves the lines before it as they were.
    public func applied(to file: String) -> String? { undone(in: file) == nil ? Self.replacing(before, by: after, in: file) : nil }
    public func undone(in file: String) -> String? { Self.replacing(after, by: before, in: file) }

    private static func replacing(_ old: [String], by new: [String], in file: String) -> String? {
        var lines = file.components(separatedBy: "\n")
        guard let place = ReplaceEdit.place(old, in: lines), place.indent == 0 else { return nil }
        lines.replaceSubrange(place.range, with: new)
        return lines.joined(separator: "\n")
    }

    /// The new lines with the indentation the file has there.
    private static func indented(_ lines: [String], like own: [String]) -> [String] {
        func bare(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces) }
        var result: [String] = [], next = 0
        for (index, line) in lines.enumerated() {
            let text = bare(line)
            if let same = own[next...].firstIndex(where: { bare($0) == text }) {
                result.append(own[same])
                next = same + 1
                continue
            }
            let replaces = next < own.count && !lines[(index + 1)...].contains { bare($0) == bare(own[next]) }
            let above = result.last ?? own[0]
            let indent = if replaces { ReplaceEdit.leading(own[next]) }
                else if text.hasPrefix("."), !bare(above).hasPrefix("."), !bare(above).hasPrefix("}") { ReplaceEdit.leading(above) + 4 }
                else { ReplaceEdit.leading(above) }
            if replaces { next += 1 }
            result.append(text.isEmpty ? "" : String(repeating: " ", count: indent) + text)
        }
        return result
    }

    // MARK: What may change

    /// What was changed, or nil when something else than what is on the list was.
    private static func changes(from old: CodeReading, to new: CodeReading, file: String) -> [String]? {
        var found: [String] = []
        let places = Set((old.pieces + new.pieces).map(\.place)).sorted()
        for place in places {
            for name in CodeReading.names + ["spacing"] {
                var was = old.pieces.filter { $0.place == place && $0.name == name }.map(\.argument)
                var now = new.pieces.filter { $0.place == place && $0.name == name }.map(\.argument)
                for argument in was { if let same = now.firstIndex(of: argument) { now.remove(at: same); was.removeFirst(where: argument) } }
                guard !now.isEmpty || !was.isEmpty else { continue }
                // A thing taken away is never on the list, and of several only the paddings of different sides can be told apart.
                guard was.count <= now.count, name == "padding" || now.count == 1 else { return nil }
                for argument in now {
                    let before = name == "padding" ? was.first { side($0) == side(argument) } : was.first
                    if name == "padding", !was.allSatisfy({ old in now.contains { side($0) == side(old) } }) { return nil }
                    guard let words = allowed(name, from: before, to: argument, at: place, in: new, file: file) else { return nil }
                    found.append(new.label(at: place).map { "「\($0)」の\(words)" } ?? words)
                }
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0).inserted }
    }

    private static func allowed(_ name: String, from old: String?, to new: String, at place: Int, in code: CodeReading, file: String) -> String? {
        let statement = code.statement(around: place)
        switch name {
        case "font":
            guard let old = old.flatMap(letters), let new = letters(new), old.rest == new.rest,
                  old.size < 17, new.size > old.size, new.size <= old.size * 2 else { return nil }
            return "小さい文字を大きくする"
        case "foregroundStyle":
            guard let old, has(#"^(\.quaternary|\.tertiary|(Color)?\.(gray|secondary|primary)\.opacity\([0-9.]+\))$"#, old),
                  [".secondary", ".primary"].contains(new) else { return nil }
            return "薄い灰色の文字を濃くする"
        case "padding":
            guard let new = amount(new), new <= 32, old.map({ amount($0).map { $0 >= 0 && new > $0 } ?? false }) ?? (new > 0 && new <= 24) else { return nil }
            return "詰まった余白を広げる"
        case "spacing":
            guard let new = Double(new), new <= 32, old.map({ Double($0).map { $0 > 0 && new > $0 } ?? false }) ?? (new > 8) else { return nil }
            return "詰まった余白を広げる"
        case "controlSize":
            // On a button without a frame of its own it changes nothing.
            guard new == ".large", old.map({ [".mini", ".small", ".regular"].contains($0) }) ?? true,
                  has(#"\.buttonStyle\(\.(bordered|glass)"#, statement) else { return nil }
            return "ボタンを大きくする"
        case "keyboardType":
            guard old == nil, let kind = keyboard(for: statement, file: file), kind == new else { return nil }
            return "入力欄に数字のキーボードを出す"
        case "formatted":
            guard old == nil, new.isEmpty, code.isAmount(at: place) else { return nil }
            return "数を3桁ごとに区切る"
        case "monospacedDigit":
            guard old == nil, new.isEmpty, statement.contains("\\(") else { return nil }
            return "変わる数字の幅をそろえる"
        default: return nil
        }
    }

    private static let sizes: [String: Double] = ["caption2": 11, "caption": 12, "footnote": 13, "subheadline": 15, "callout": 16, "body": 17,
                                                  "headline": 17, "title3": 20, "title2": 22, "title": 28, "largeTitle": 34]

    /// How big the letters are, and what else the font says; never the same for a named size and one in points.
    private static func letters(_ font: String) -> (size: Double, rest: String)? {
        if let part = groups(#"^(?:Font)?\.system\(size:([0-9.]+)(.*)$"#, font), let size = Double(part[0]) { return (size, part[1]) }
        guard let part = groups(#"^(?:Font)?\.(\w+)(.*)$"#, font), let size = sizes[part[0]] else { return nil }
        return (size, part[1])
    }

    private static func side(_ padding: String) -> String { groups(#"^(\.\w+|\[[.\w,]*\])"#, padding)?[0] ?? "" }

    private static func amount(_ padding: String) -> Double? {
        let number = padding.dropFirst(side(padding).count).drop { $0 == "," }
        return number.isEmpty ? 16 : Double(number)
    }

    /// The keyboard for a field whose text is read as a number; nil when it is not, may be below zero, or nothing would put the keyboard away.
    private static func keyboard(for statement: String, file: String) -> String? {
        guard let field = groups(#"TextField\("([^"]*)",(?:text|value):\$(\w+)"#, statement), !statement.contains(".onSubmit"),
              !has("温度|気温|増減|残高|差額|緯度|経度|標高|マイナス", field[0]), !statement.contains(".keyboardType("),
              has(#"\b(Form|List|ScrollView)\b|\.toolbar\b"#, file) else { return nil }
        let name = NSRegularExpression.escapedPattern(for: field[1])
        if has("\\b(Double|Decimal|Float)\\(\(name)\\b|\\b\(name)\\s*:\\s*(Double|Decimal|Float)\\b", file) { return ".decimalPad" }
        return has("\\bInt\\(\(name)\\b|\\b\(name)\\s*:\\s*Int\\b", file) ? ".numberPad" : nil
    }

    private static func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}

private extension Array where Element == String {
    mutating func removeFirst(where value: String) { if let index = firstIndex(of: value) { remove(at: index) } }
}
