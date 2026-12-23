import Foundation

/// A field on the screen whose content goes nowhere: 2026-12-24, asked for a memo on each plant, the sheet had
/// `TextField("メモ", text: $note)`, and the only line that read `note` had been taken out by a repair. It built, its tests
/// passed, and what was typed was gone. Found when nothing in the view reads the value and nothing but input fields gets its binding.
public enum UnreadInputCheck {
    static let fields: Set = ["TextField", "TextEditor", "SecureField", "Toggle", "Slider", "Picker", "Stepper", "DatePicker", "ColorPicker"]

    /// Only what this run wrote.
    public static func diagnostics(rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        SwiftOutline.iPhoneFiles(under: rootURL).filter { savedFiles.contains($0.path) }.flatMap { file -> [Finding] in
            let old = Set(findings(in: file.path, before(file.path) ?? "").map(\.name))
            return findings(in: file.path, file.text).filter { !old.contains($0.name) }
        }.map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int, name: String

        var message: String {
            "入力欄の `\(name)` に利用者が入れた内容が、どこにも使われていません。ビルドもテストも通りますが、入れたものは保存も表示もされずに消えます。"
                + "この画面で決定や保存をする所で、`\(name)` を実際に保存してください。"
                + "呼んでいる保存の関数がまだ `\(name)` を受け取らないときは、引数に `\(name): \(name)` を足して呼んでください(関数の側は、この後に直します)。"
                + "入力欄は消さないでください。"
        }
    }

    static func findings(in path: String, _ text: String) -> [Finding] {
        let source = SwiftOutline(path: path, text: text)
        return source.views.flatMap { view in
            source.ranges(#"@State\s+(?:private\s+)?var\s+(\w+)"#, in: view.body).compactMap { found -> Finding? in
                let name = source.code.substring(with: found.range(at: 1))
                let bindings = source.ranges("\\$\(name)\\b", in: view.body).map(\.range.location)
                guard let first = bindings.first, bindings.allSatisfy({ isInField($0, of: source) }),
                      !isRead(name, in: source.written(in: view.body)) else { return nil }
                return Finding(path: path, line: source.line(of: first), name: name)
            }
        }
    }

    private static func isInField(_ place: Int, of source: SwiftOutline) -> Bool {
        guard let start = source.parenthesis(around: place), let called = source.callee(before: start) else { return false }
        return fields.contains(source.code.substring(with: called.range(at: 1)))
    }

    /// Looked for in the text as written, since a value is often read inside a string. A label (`note:`), a member of something
    /// else (`plant.note`), the declaration and a new value do not read it.
    static func isRead(_ name: String, in text: String) -> Bool {
        let source = text as NSString
        guard let regex = try? NSRegularExpression(pattern: "(?<![\\w$])\(name)(?!\\w)") else { return true }
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).contains { found in
            let before = source.substring(to: found.range.location).suffix(40), after = source.substring(from: found.range.upperBound).prefix(8)
            func ends(_ pattern: String) -> Bool { before.range(of: pattern + "$", options: .regularExpression) != nil }
            func begins(_ pattern: String) -> Bool { after.range(of: "^" + pattern, options: .regularExpression) != nil }
            if ends(#"\."#), !ends(#"\bself\."#) { return false }
            if ends(#"\b(var|let)\s+"#) || begins(#"\s*=(?!=)"#) { return false }
            return !(ends(#"[(,]\s*"#) && begins(#"\s*:"#))
        }
    }
}
