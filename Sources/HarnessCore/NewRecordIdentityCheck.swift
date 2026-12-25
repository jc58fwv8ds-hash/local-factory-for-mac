import Foundation

/// A second, same-kind record made right after the first, with nothing to tell it was this one and not some other one found
/// by a guess over a re-read list (2026-12-24: 「植物ごとにメモを書けるようにして」; `store.add(name:interval:)` returned nothing, so
/// `AddPlantSheet` wrote the note to `store.plants.first!` — sorted by `lastWatered`, the plant just watered, not the plant
/// just made. The second plant's memo landed on the first. Build and tests passed; a single plant never shows it, and
/// neither does a test that never makes two). This does not claim the code is wrong — `.first`/`.last` after an insert is
/// correct under plenty of sort orders — only that nothing proves it right, and nothing in the project's own tests does either.
public enum NewRecordIdentityCheck {
    /// Only what this run wrote, and only while no test in the project already puts two of the kind under test.
    public static func diagnostics(rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        let saved = SwiftOutline.iPhoneFiles(under: rootURL).filter { savedFiles.contains($0.path) }
        let risky = saved.flatMap { file -> [Finding] in
            let found = findings(in: file.path, file.text)
            guard !found.isEmpty, found.count > (before(file.path).map { findings(in: file.path, $0).count } ?? 0) else { return [] }
            return found
        }
        guard !risky.isEmpty else { return [] }
        let tests = TestFailureAnalyzer.swiftFiles(under: rootURL).filter { $0.contains("Tests/") }
            .compactMap { path in (try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8)).map { ($0) } }
        return risky.filter { !isVerified($0, by: tests) }
            .map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int
        /// As written: `add`, `updateNote`.
        let made: String, aimed: String

        var message: String {
            "`\(made)` で新しく作ったものに、直後の `\(aimed)` が、作ったばかりのそれではなく、作り直したリストの先頭・末尾から拾って渡しています。"
                + "同じ種類のものを2つ目、3つ目と作ったとき、並び順しだいで別のものに渡ってしまいます(ビルドもテストも通ります。1つしか作らない間は気づけません)。"
                + "`\(made)` が作ったものへの参照をそのまま使うように直すか(戻り値で受け取る、または対象を直接渡す)、"
                + "直せないなら2つ以上作って別々の値を渡し、それぞれが渡した本人に付くことを確かめるテストを追加してください。"
        }
    }

    /// `made` is a bare `receiver.verb(...)` statement; `aimed` is a later call on the same receiver whose argument picks
    /// an item from a re-read collection by position (`.first!`, `.last!`, `[0]`) instead of using what `made` returned.
    static func findings(in path: String, _ text: String) -> [Finding] {
        let source = SwiftOutline(path: path, text: text)
        let madeCalls = source.ranges(#"(?:^|[{;\n])[ \t]*(\w+)\.(add\w*|create\w*|make\w*|insert\w*|register\w*)\s*\("#)
        guard !madeCalls.isEmpty else { return [] }
        let aimedCalls = source.ranges(#"\b(\w+)\.\w+\s*\([^(){}]*\b(\w+)\.\w+(?:\.(first|last)!|\[0\])"#)
        var result: [Finding] = []
        for made in madeCalls {
            let receiver = source.code.substring(with: made.range(at: 1)), verb = source.code.substring(with: made.range(at: 2))
            guard let aimed = aimedCalls.first(where: { $0.range.location > made.range.upperBound
                && source.code.substring(with: $0.range(at: 2)) == receiver }) else { continue }
            let aimedName = source.code.substring(with: aimed.range)
            let calledFunction = aimedName.prefix { $0 != "(" }.components(separatedBy: ".").dropFirst().first ?? aimedName
            result.append(Finding(path: path, line: source.line(of: made.range(at: 1).location), made: verb, aimed: calledFunction))
        }
        return result
    }

    /// A test that makes the same kind of thing at least twice and aims the same way at least twice with different words,
    /// checked by at least two `#expect`/`XCTAssert`: not proof the values land right, but proof two were ever tried at all.
    private static func isVerified(_ finding: Finding, by tests: [String]) -> Bool {
        tests.contains { test in
            guard occurrences(of: finding.made, calledIn: test) >= 2 else { return false }
            let aims = Set(matches(#"\.\#(NSRegularExpression.escapedPattern(for: finding.aimed))\s*\(([^()]*)\)"#, in: test))
            guard aims.count >= 2 else { return false }
            return occurrences(of: #"#expect\(|XCTAssert"#, calledIn: test, isRegex: true) >= 2
        }
    }

    private static func occurrences(of pattern: String, calledIn text: String, isRegex: Bool = false) -> Int {
        let escaped = isRegex ? pattern : #"\."# + NSRegularExpression.escapedPattern(for: pattern) + #"\s*\("#
        return matches(escaped, in: text).count
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }
}
