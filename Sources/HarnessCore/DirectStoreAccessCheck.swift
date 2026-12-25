import Foundation

/// A SwiftData-managed store changed from underneath it, by a raw SQL statement run through SQLite's own C API
/// (2026-12-25, real-use test ③3a: 「植物ごとに置き場所を登録できるようにして」 added `Store.init`'s own
/// `sqlite3_open` + `ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT`, beside the `@Model` `Plant` it was also declaring
/// the new column on. No loss happened this one time, but SwiftData does not know this table was touched: a second
/// identical migration, a concurrent open, or a later SwiftData schema change has nothing standing in its way).
/// Builds and tests pass, since nothing here fails to compile or run; only a store SwiftData itself disagrees with
/// would show it, and `StoredDataCheck` only watches `@Model`'s own declared properties, not SQL run beside them.
public enum DirectStoreAccessCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        let files = SwiftOutline.iPhoneFiles(under: rootURL)
        // Only where there is a SwiftData store to clash with; a project with no `@Model` is not this incident.
        guard files.contains(where: { $0.text.range(of: #"@Model\b"#, options: .regularExpression) != nil }) else { return [] }
        return files.flatMap { findings(in: $0.path, $0.text) }
            .map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int, statement: String

        var message: String {
            "`sqlite3_open`で開いた接続に対し、SwiftDataが管理するはずのストアへ直接 `\(statement)` を実行しています。"
                + "SwiftDataはこの変更を知らないので、同じ変更をもう一度試みて失敗する、同時に開いていたSwiftData側と衝突する、"
                + "次にSwiftData自身のスキーマが変わった時に食い違う、のどれかが起こりえます(今回は実害が無くても、ビルドもテストも検出しません)。"
                + "この直接操作を外し、同じ変更はSwiftDataの`SchemaMigrationPlan`/`VersionedSchema`として書いてください。ほかの所は変えないでください。"
        }
    }

    private static let mutatingVerb = #"(?:ALTER|UPDATE|DELETE|DROP|INSERT|CREATE|REPLACE)\b"#

    /// Reads the written text itself (not a blanked outline: the SQL to report is inside the very string literals an
    /// outline blanks out), line by line, so a comment or a string this plain a check cannot tell apart from code is
    /// the one acceptable risk here, same as elsewhere in this family.
    static func findings(in path: String, _ text: String) -> [Finding] {
        guard text.range(of: #"\bsqlite3_open\s*\("#, options: .regularExpression) != nil else { return [] }
        guard let regex = try? NSRegularExpression(
            pattern: #"\bsqlite3_(?:exec|prepare(?:_v2)?)\s*\([^"\n]*"(\#(mutatingVerb)[^"]*)""#,
            options: [.caseInsensitive]) else { return [] }
        let full = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: full).compactMap { match -> Finding? in
            guard let range = Range(match.range(at: 1), in: text) else { return nil }
            let line = text[text.startIndex..<range.lowerBound].reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
            return Finding(path: path, line: line, statement: String(text[range]))
        }
    }
}
