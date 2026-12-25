import Foundation

/// `@Attribute(.unique)` on a field that is not what tells two records apart, when every new one starts the same (2026-12-25:
/// 「植物ごとにメモを書けるようにして」 put it on `note: String = ""`; the second plant's insert collided with the first's shared
/// `""`, and SwiftData kept one of them under the other's identity. Builds and tests pass, since both begin empty; only a
/// second real row shows it). Uniqueness belongs on `id`/`identifier`, not on a value every new instance starts sharing.
public enum SharedIdentityCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, name: String, shared: String

        var message: String {
            "`\(name)` に `@Attribute(.unique)` が付いていますが、既定値は新しく作るたびに同じ \(shared) です。"
                + "2件目を作った時点で1件目と同じ一意の値になり、SwiftData が2件目を1件目と同じものとして扱います"
                + "（上書きされる・消える・前のデータを開けなくなる、のどれかが起きます）。"
                + "一意にすべきは `id` のような項目で、`\(name)` ではありません。`.unique` を外すか、`id` の側へ付け替えてください。"
        }
    }

    /// Lines of `@Attribute(.unique) var name: Type = shared` (or the option written in a list) inside an `@Model` class,
    /// where `name` does not look like the identifier and the default is the same for every new instance.
    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.ranges(#"@Model\b[^{}]*?\bclass\s+\w+[^{}]*\{"#).flatMap { found -> [Finding] in
                guard let body = source.block(at: found.range.upperBound - 1) else { return [] }
                let lines = source.written(in: body).components(separatedBy: "\n")
                var lineNumber = source.line(of: body.lowerBound)
                var result: [Finding] = []
                for line in lines {
                    defer { lineNumber += 1 }
                    guard line.range(of: #"@Attribute\s*\(\s*(\[[^\]]*\.unique\b[^\]]*\]|\.unique\b)"#, options: .regularExpression) != nil
                    else { continue }
                    let groups = Substring(line).capturedGroups(#"\bvar\s+(\w+)\s*:\s*[^={}\n]+?\s*=\s*(.+?)\s*(?:;\s*)?$"#)
                    guard groups.count == 2, let name = groups[0], let value = groups[1] else { continue }
                    guard !isIdentifierName(name), let shared = sharedDescription(of: value) else { continue }
                    result.append(Finding(path: file.path, line: lineNumber, name: name, shared: shared))
                }
                return result
            }
        }
    }

    private static func isIdentifierName(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered == "id" || lowered == "uuid" || lowered.hasSuffix("id") || lowered.hasSuffix("identifier")
    }

    /// Nil unless the written default is a plain constant with nothing of its own to tell two instances apart.
    private static func sharedDescription(of value: String) -> String? {
        switch value {
        case "\"\"": "空の文字列"
        case "0", "0.0": "0"
        case "false": "false"
        case "[]": "空の配列"
        default: nil
        }
    }
}

private extension Substring {
    /// Each capturing group of the first match, `nil` where the group did not take part.
    func capturedGroups(_ pattern: String) -> [String?] {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: String(self), range: NSRange(startIndex..., in: self)) else { return [] }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: self).map { String(self[$0]) }
        }
    }
}
