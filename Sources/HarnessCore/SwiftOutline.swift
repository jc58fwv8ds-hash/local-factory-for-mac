import Foundation

/// A Swift file as nested blocks, for checks that must know what stands inside what. Not a parser: strings and comments are
/// blanked out, the braces counted. Offsets are UTF-16.
struct SwiftOutline {
    struct View { let name: String, source: SwiftOutline, body: Range<Int> }

    let path: String
    private let text: NSString
    /// The same length as the text, with blanks for what is not code.
    let code: NSString
    var count: Int { code.length }

    init(path: String, text: String) {
        self.path = path
        self.text = text as NSString
        code = Self.blanked(Array(text.utf16))
    }

    /// The Swift files of a project that builds an iPhone app, without its tests. Empty for any other project.
    static func iPhoneFiles(under root: URL) -> [(path: String, text: String)] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        guard entries.filter({ $0.pathExtension == "xcodeproj" }).contains(where: {
            (try? String(contentsOf: $0.appendingPathComponent("project.pbxproj"), encoding: .utf8))?.contains("IPHONEOS_DEPLOYMENT_TARGET") == true
        }) else { return [] }
        return TestFailureAnalyzer.swiftFiles(under: root).filter { !$0.contains("Tests/") }.sorted().compactMap { path in
            (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)).map { (path, $0) }
        }
    }

    var views: [View] {
        ranges(#"\bstruct\s+(\w+)[^{}]*:[^{}]*\bView\b[^{}]*\{"#).compactMap { match in
            block(at: match.range.upperBound - 1).map { View(name: code.substring(with: match.range(at: 1)), source: self, body: $0) }
        }
    }

    /// What a sheet, a cover or a popover opens, and what a window begins with: from the call to the end of its last closure.
    func screens(in range: Range<Int>) -> [Range<Int>] {
        calls(#"\.(sheet|fullScreenCover|popover)\s*(?=[({])|\bWindowGroup\s*(?=[({])"#, in: range)
    }

    /// `.toolbar { … }` with something to press that is drawn in the bar; the row above the keyboard needs no stack.
    func toolbars(in range: Range<Int>) -> [Range<Int>] {
        calls(#"\.toolbar\s*(?=[({])"#, in: range).filter { bar in
            guard contains("{", in: bar), matches(#"\b(Button|Menu|NavigationLink|EditButton|ShareLink)\b"#, in: bar) else { return false }
            let places = ranges(#"placement\s*:\s*\.(\w+)"#, in: bar).map { code.substring(with: $0.range(at: 1)) }
            return places.isEmpty || places.contains { $0 != "keyboard" }
        }
    }

    /// The blocks of these containers: `NavigationStack { … }`.
    func blocks(of names: Set<String>, in range: Range<Int>) -> [Range<Int>] {
        calls(#"\b("# + names.sorted().joined(separator: "|") + #")\s*(?=[({])"#, in: range)
    }

    /// The buttons that show on a swiped row: `.swipeActions { … }`.
    func swipes(in range: Range<Int>) -> [Range<Int>] { calls(#"\.swipeActions\s*(?=[({])"#, in: range) }

    /// The questions before something is done: `.confirmationDialog(…) { … }`, `.alert(…) { … }`.
    func confirmations(in range: Range<Int>) -> [Range<Int>] { calls(#"\.(confirmationDialog|alert)\s*(?=\()"#, in: range) }

    /// `.onLongPressGesture { … }`, with or without `minimumDuration:`/`perform:` arguments.
    func longPresses(in range: Range<Int>) -> [Range<Int>] { calls(#"\.onLongPressGesture\s*(?=[({])"#, in: range) }

    /// `.contextMenu { … }`.
    func contextMenus(in range: Range<Int>) -> [Range<Int>] { calls(#"\.contextMenu\s*(?=[({])"#, in: range) }

    /// `Button(role: .destructive) { … }`, each with its closures.
    func destructiveButtons(in range: Range<Int>) -> [Range<Int>] {
        calls(#"\bButton\s*(?=\()"#, in: range).filter { matches(#"^Button\s*\([^{}]*\brole\s*:\s*(ButtonRole)?\.destructive"#, in: $0) }
    }

    /// The names that get a value here: `isAsking = true`, `model.chosen = plant`, `isAsking.toggle()`.
    func assigned(in range: Range<Int>) -> Set<String> {
        Set(ranges(#"\b(\w+)(\s*=(?!=)|\.toggle\s*\()"#, in: range).map { code.substring(with: $0.range(at: 1)) })
    }

    /// Both are modifiers of the same view, one after the other with only modifiers between.
    func areOnOneView(_ one: Range<Int>, _ other: Range<Int>) -> Bool {
        let (first, second) = one.lowerBound < other.lowerBound ? (one, other) : (other, one)
        return modifiers(after: first.upperBound).contains { $0.lowerBound == second.lowerBound }
    }

    /// What can be pressed and takes a `.buttonStyle`, each with its closures and without its modifiers.
    func buttons(in range: Range<Int>) -> [Range<Int>] {
        calls(#"\b(Button|NavigationLink|Link|Menu|ShareLink|PhotosPicker)\s*(?=[({])"#, in: range)
    }

    /// The modifiers that follow a view, in their order: `.padding()`, `.tint(.red)`, …
    func modifiers(after end: Int) -> [Range<Int>] {
        var found: [Range<Int>] = [], end = end
        while case let next = code.range(of: #"^\s*\.\w+\s*"#, options: .regularExpression, range: NSRange(location: end, length: count - end)),
              next.location != NSNotFound {
            found.append(code.range(of: ".", options: [], range: next).location..<callEnd(next.upperBound))
            end = callEnd(next.upperBound)
        }
        return found
    }

    /// Where these views are made: `AddView(`.
    func uses(of names: Set<String>, in range: Range<Int>) -> [(String, Int)] {
        guard !names.isEmpty else { return [] }
        return ranges(#"(?<![\w.])("# + names.sorted().joined(separator: "|") + #")\s*[({]"#, in: range)
            .map { (code.substring(with: $0.range(at: 1)), $0.range.location) }
    }

    /// The words on the buttons, as written.
    func buttonNames(in range: Range<Int>) -> [String] {
        ranges(#"\bButton\s*\("#, in: range).compactMap { match in
            let rest = text.substring(with: NSRange(location: match.range.upperBound, length: range.upperBound - match.range.upperBound))
            guard let word = rest.range(of: #"^\s*"[^"\\]+""#, options: .regularExpression) else { return nil }
            return rest[word].trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\t"))
        }
    }

    /// `.clipShape` of `.clipShape(Circle())`.
    func name(of modifier: Range<Int>) -> String {
        code.substring(with: code.range(of: #"\.\w+"#, options: .regularExpression, range: NSRange(modifier)))
    }

    /// As written, strings and comments with it.
    func written(in range: Range<Int>) -> String { text.substring(with: NSRange(range)) }

    var lines: [String] { text.components(separatedBy: "\n") }

    func line(of offset: Int) -> Int { text.substring(to: offset).components(separatedBy: "\n").count }

    func contains(_ word: String, in range: Range<Int>) -> Bool {
        code.range(of: word, options: [], range: NSRange(range)).location != NSNotFound
    }

    func matches(_ pattern: String, in range: Range<Int>? = nil) -> Bool { !ranges(pattern, in: range).isEmpty }

    func occurrences(of pattern: String) -> Int { ranges(pattern).count }

    // MARK: - Blocks

    func ranges(_ pattern: String, in range: Range<Int>? = nil) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: code as String, options: [.withTransparentBounds], range: NSRange(range ?? 0..<count))
    }

    /// Each call with its parentheses and all its trailing closures (`{ … } detail: { … }`).
    func calls(_ pattern: String, in range: Range<Int>) -> [Range<Int>] {
        ranges(pattern, in: range).map { $0.range.location..<callEnd($0.range.upperBound) }
    }

    /// Behind the parentheses that open here, if any, and the closures after them.
    private func callEnd(_ start: Int) -> Int {
        var end = start
        if character(end) == "(", let inside = block(at: end) { end = inside.upperBound }
        while let next = opening(after: end), let inside = block(at: next) { end = inside.upperBound }
        return end
    }

    /// The brace that opens the next trailing closure, with or without its label.
    private func opening(after end: Int) -> Int? {
        let rest = NSRange(location: end, length: count - end)
        let found = code.range(of: #"^\s*(\w+\s*:\s*)?\{"#, options: .regularExpression, range: rest)
        return found.location == NSNotFound ? nil : found.location + found.length - 1
    }

    /// From an opening bracket to behind the one that closes it.
    func block(at start: Int) -> Range<Int>? {
        var depth = 0
        for index in start..<count {
            switch character(index) {
            case "{", "(", "[": depth += 1
            case "}", ")", "]":
                depth -= 1
                if depth == 0 { return start..<(index + 1) }
            default: continue
            }
        }
        return nil
    }

    /// The parenthesis still open at a place; nil when a closure or a list of its own opens first.
    func parenthesis(around place: Int) -> Int? {
        var depth = 0
        for index in stride(from: min(place, count - 1), through: 0, by: -1) {
            switch character(index) {
            case ")", "]", "}": if index < place { depth += 1 }
            case "(" where depth == 0: return index
            case "(", "[", "{":
                guard depth > 0 else { return nil }
                depth -= 1
            default: continue
            }
        }
        return nil
    }

    /// What stands before a parenthesis: `store.add`, with `add` as its first group.
    func callee(before start: Int) -> NSTextCheckingResult? {
        let from = code.rangeOfCharacter(from: .newlines, options: .backwards, range: NSRange(location: 0, length: start)).location
        return ranges(#"(?:[\w?]+\.)*(\w+)\s*$"#, in: (from == NSNotFound ? 0 : from)..<start).first
    }

    func character(_ index: Int) -> Character? {
        guard index < count, let scalar = Unicode.Scalar(code.character(at: index)) else { return nil }
        return Character(scalar)
    }

    /// Strings and comments become blanks; line ends stay.
    private static func blanked(_ text: [UInt16]) -> NSString {
        let quote = UInt16(34), slash = UInt16(47), star = UInt16(42), back = UInt16(92), line = UInt16(10), blank = UInt16(32)
        var out = text, index = 0
        func at(_ offset: Int) -> UInt16 { offset < text.count ? text[offset] : 0 }
        func blankOut(to end: Int) {
            for place in index..<min(end, text.count) where text[place] != line { out[place] = blank }
            index = min(end, text.count)
        }
        while index < text.count {
            if text[index] == slash, at(index + 1) == slash {
                blankOut(to: text[index...].firstIndex(of: line) ?? text.count)
            } else if text[index] == slash, at(index + 1) == star {
                var end = index + 2
                while end < text.count, !(text[end] == star && at(end + 1) == slash) { end += 1 }
                blankOut(to: end + 2)
            } else if text[index] == quote {
                let isLong = at(index + 1) == quote && at(index + 2) == quote
                var end = index + (isLong ? 3 : 1)
                while end < text.count {
                    if text[end] == back { end += 2; continue }
                    if isLong ? (text[end] == quote && at(end + 1) == quote && at(end + 2) == quote) : (text[end] == quote || text[end] == line) { break }
                    end += 1
                }
                blankOut(to: end + (isLong ? 3 : 1))
            } else {
                index += 1
            }
        }
        return String(utf16CodeUnits: out, count: out.count) as NSString
    }
}
