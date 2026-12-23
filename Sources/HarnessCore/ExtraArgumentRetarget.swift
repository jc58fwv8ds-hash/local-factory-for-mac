import Foundation

/// A call that hands over a value its function does not take yet (2026-12-24: asked for a memo on each plant, the new sheet called
/// `store.add(name:interval:note:)` and the list `AddPlantSheet(plant: plant)`; the errors named the callers, whose repairs dropped
/// the values, and the run said 「できました」 with a memo field that saved nothing). The function's own file is the one to change.
/// Left to the caller when the call is wrong in another way too, or hands over nothing of its own (2026-12-13:
/// `ArtifactPlanSession(command:)` for an initializer that takes five other things; 2026-12-23: `lastWatered: Date()`).
public enum ExtraArgumentRetarget {
    static let maximumSurroundings = 800

    public static func retarget(_ diagnostics: [BuildFailureDiagnostic], rootURL: URL) -> [BuildFailureDiagnostic] {
        var told = Set<String>()
        return diagnostics.compactMap { diagnostic in
            guard let line = diagnostic.line, !diagnostic.relativePath.contains("Tests/"), diagnostic.message.range(of: opening, options: .regularExpression) != nil,
                  !diagnostics.contains(where: { $0.relativePath == diagnostic.relativePath && $0.line == line && $0 != diagnostic }),
                  let text = try? String(contentsOf: rootURL.appendingPathComponent(diagnostic.relativePath), encoding: .utf8),
                  let call = Call(at: line, column: diagnostic.column ?? 1, in: SwiftOutline(path: diagnostic.relativePath, text: text)),
                  case let extra = call.extra(diagnostic.message), !extra.isEmpty, extra.allSatisfy(\.isOfTheCaller),
                  let found = declaration(of: call.name, under: rootURL) else { return diagnostic }
            let names = extra.compactMap(\.label)
            guard told.insert(found.path + call.name + names.joined(separator: ",")).inserted else { return nil }
            let values = names.map { "`\($0)`" }.joined(separator: "と")
            return BuildFailureDiagnostic(
                validationKind: diagnostic.validationKind, relativePath: found.path, line: found.line, column: nil,
                message: "\((diagnostic.relativePath as NSString).lastPathComponent) の \(line) 行目が `\(call.text)` と呼んでいますが、"
                    + "`\(call.name)` はまだ \(values) を受け取りません。`\(call.name)` が \(values) を受け取れるようにし、渡された値を実際に使ってください"
                    + "(保存する関数なら一緒に保存する。画面なら、渡されたものを初めから表示し、保存もそれに対して行う)。"
                    + "ほかの所からの呼び出しがそのまま通るように、足す引数には初期値(ふさわしい値が無いときは nil)を付けてください。"
                    + "呼び出している所:\n\(call.surroundings)")
        }
    }

    static let opening = #"^(extra argument '\w+' in call|extra arguments at positions #\d|argument passed to call that takes no arguments)"#

    /// The one type or function of that name in the app's own code.
    static func declaration(of name: String, under root: URL) -> (path: String, line: Int)? {
        let kind = name.first?.isUppercase == true ? "(?:struct|class|actor)" : "func"
        let found = TestFailureAnalyzer.swiftFiles(under: root).filter { !$0.contains("Tests/") }.flatMap { path -> [(path: String, line: Int)] in
            guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else { return [] }
            let source = SwiftOutline(path: path, text: text)
            return source.ranges("\\b\(kind)\\s+\(name)\\b").map { (path, source.line(of: $0.range.location)) }
        }
        return found.count == 1 ? found[0] : nil
    }

    struct Argument: Equatable {
        let label: String?
        /// Without what stands in strings.
        let value: String

        /// Something the caller has: not written out there, and not its own switch (`$isPresented`) or a piece of code.
        var isOfTheCaller: Bool {
            guard label != nil, !value.hasPrefix("$"), !value.hasPrefix("{") else { return false }
            return TypeCheckTimeoutHints.matches(#"(?<![\w.])([a-z]\w*)"#, in: value).contains { !["true", "false", "nil", "try", "await"].contains($0) }
        }
    }

    /// The innermost call around a place in a file.
    struct Call {
        let name: String, text: String, surroundings: String
        let arguments: [Argument]

        /// `column` counts bytes, as the compiler does.
        init?(at line: Int, column: Int, in source: SwiftOutline) {
            let lines = source.lines
            guard (1...lines.count).contains(line) else { return nil }
            let before = String(decoding: Array(lines[line - 1].utf8.prefix(max(0, column - 1))), as: UTF8.self)
            let place = lines[..<(line - 1)].reduce(0) { $0 + $1.utf16.count + 1 } + before.utf16.count
            guard let start = source.parenthesis(around: place), let inside = source.block(at: start), let called = source.callee(before: start) else { return nil }
            name = source.code.substring(with: called.range(at: 1))
            text = source.written(in: called.range.location..<inside.upperBound)
            arguments = Self.arguments(in: (inside.lowerBound + 1)..<(inside.upperBound - 1), of: source)
            surroundings = String(lines[max(0, line - 6)..<min(lines.count, line + 2)].joined(separator: "\n").prefix(maximumSurroundings))
        }

        /// The arguments an error calls too many.
        func extra(_ message: String) -> [Argument] {
            if let label = TypeCheckTimeoutHints.matches(#"^extra argument '(\w+)'"#, in: message).first { return arguments.filter { $0.label == label } }
            guard message.hasPrefix("extra arguments") else { return arguments }
            let places = TypeCheckTimeoutHints.matches(#"#(\d+)"#, in: message).compactMap(Int.init)
            return places.allSatisfy { (1...max(1, arguments.count)).contains($0) } ? places.map { arguments[$0 - 1] } : []
        }

        private static func arguments(in range: Range<Int>, of source: SwiftOutline) -> [Argument] {
            var ends: [Int] = [], index = range.lowerBound
            while index < range.upperBound {
                switch source.character(index) {
                case "(", "[", "{": index = source.block(at: index)?.upperBound ?? range.upperBound
                case ",": ends.append(index); index += 1
                default: index += 1
                }
            }
            return zip([range.lowerBound] + ends.map { $0 + 1 }, ends + [range.upperBound]).compactMap { from, to in
                let word = source.code.substring(with: NSRange(from..<to)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !source.written(in: from..<to).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                guard let label = word.range(of: #"^\w+\s*:"#, options: .regularExpression) else { return Argument(label: nil, value: word) }
                return Argument(label: word[label].dropLast().trimmingCharacters(in: .whitespaces),
                                value: word[label.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
}
