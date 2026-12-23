import Foundation

/// A change to a stored object that is gone at the next start: the object came from a property that makes a `ModelContext` of
/// its own each time it is read, and another context was saved. 2026-12-24: `if let plant = store.plants.last { plant.note = note }`
/// followed by `try? modelContext.save()`: the memo was not in the list right after, came up to 20 seconds later, and was lost
/// when the app was ended before that. Measured on iOS 27: with `try? plant.modelContext?.save()` it is there at once and stays.
/// Not seen here: an object handed on to another view or function before it is changed.
public enum LostObjectChangeCheck {
    /// Only what this run wrote.
    public static func diagnostics(rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        let files = SwiftOutline.iPhoneFiles(under: rootURL), lenders = lenders(in: files.map(\.text))
        return files.filter { savedFiles.contains($0.path) }.flatMap { file -> [Finding] in
            let found = findings(in: file.path, file.text, lenders: lenders)
            guard found.count > (before(file.path).map { findings(in: file.path, $0, lenders: lenders).count } ?? 0) else { return [] }
            return found
        }.map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int
        /// 「store.plants」, 「plant」 (nil when it is changed without a name), 「note」.
        let source: String, object: String?, property: String

        var message: String {
            let name = object ?? "item"
            return "`\(source)` から取り出したものの `\(property)` を書き換えていますが、その変更は保存されません。"
                + "`\(source)` は読むたびに新しい ModelContext を作るので、ほかの context を save() しても、この変更は残りません。"
                + "ビルドもテストも通りますが、画面にすぐ出ず、アプリを終えると消えます。"
                + (object == nil ? "取り出したものを `if let \(name) = …` で受けてから書き換え、" : "書き換えた")
                + "すぐ後に `try? \(name).modelContext?.save()` を足してください。ほかの所は変えないでください。"
        }
    }

    /// The properties and functions that hand out what a context made there and then has fetched.
    static func lenders(in texts: [String]) -> Set<String> {
        Set(texts.flatMap { text -> [String] in
            let source = SwiftOutline(path: "", text: text)
            return source.ranges(#"\b(?:var\s+(\w+)\s*:[^={}\n]*|func\s+(\w+)[^{}]*->[^{}]*)\{"#).compactMap { found in
                guard let body = source.block(at: found.range.upperBound - 1), source.matches(#"\bModelContext\s*\("#, in: body),
                      source.matches(#"\.fetch\s*\("#, in: body) else { return nil }
                let name = [1, 2].map(found.range(at:)).first { $0.location != NSNotFound }
                return name.map(source.code.substring(with:))
            }
        })
    }

    static func findings(in path: String, _ text: String, lenders: Set<String>) -> [Finding] {
        guard !lenders.isEmpty else { return [] }
        let source = SwiftOutline(path: path, text: text), lent = #"((?:\w+\??\.)+(?:"# + lenders.sorted().joined(separator: "|") + #"))\b"#
        func word(_ range: NSRange) -> String { source.code.substring(with: range) }
        let named = source.ranges(#"\b(if\s+|while\s+|,\s*)?(?:let|var)\s+(\w+)\s*=\s*"# + lent).compactMap { found -> Finding? in
            let object = word(found.range(at: 2))
            guard let scope = source.scope(from: found.range.upperBound, isCondition: found.range(at: 1).location != NSNotFound),
                  let change = source.ranges("\\b\(object)\\.(\\w+)\\s*[-+*/]?=(?!=)", in: scope).first,
                  !source.matches("\\b\(object)\\.modelContext\\b|\\.insert\\s*\\(\\s*\(object)\\b", in: scope) else { return nil }
            return Finding(path: path, line: source.line(of: change.range.location), source: word(found.range(at: 3)), object: object,
                           property: word(change.range(at: 1)))
        }
        let nameless = source.ranges(#"(?m)^[ \t]*"# + lent + #"[^\n;{}=]*\.(\w+)\s*[-+*/]?=(?!=)"#).map {
            Finding(path: path, line: source.line(of: $0.range(at: 1).location), source: word($0.range(at: 1)), object: nil, property: word($0.range(at: 2)))
        }
        return (named + nameless).sorted { $0.line < $1.line }
    }
}

private extension SwiftOutline {
    /// Where a name bound here can be used: the block of its condition, or the rest of the block it stands in.
    func scope(from start: Int, isCondition: Bool) -> Range<Int>? {
        var index = start
        while index < count {
            switch character(index) {
            case "(", "[": index = block(at: index)?.upperBound ?? count
            case "{":
                guard let inner = block(at: index) else { return nil }
                if isCondition { return inner }
                index = inner.upperBound
            case "}": return isCondition ? nil : start..<index
            default: index += 1
            }
        }
        return isCondition ? nil : start..<count
    }
}
