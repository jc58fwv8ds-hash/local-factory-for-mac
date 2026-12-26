import Foundation

/// Somewhere makes its own `ModelContext`, changes a property of a value this same context never fetched or
/// created — a function's own parameter, a view's own stored property, anything from outside this one block — and
/// saves. SwiftData's save only persists a change made through the context that already tracks the object; a value
/// handed in from elsewhere (almost always another context, since the common shape is a `Store` whose other methods
/// each make their own context too) is not tracked here, so the change is silently lost and `try? context.save()`
/// swallows the resulting error. Whether `insert` is also called makes no difference — confirmed broken both with
/// and without it (below).
/// 2026-12-26, redo-26 (real iOS Simulator runs + direct SQLite reads of the installed app's own store, before
/// writing this check): three independent, differently-shaped confirmations of the same underlying defect —
/// - `Store.water(plant:)` (`Models/Plant.swift`): mutates the parameter, then `insert`s it. Tapping 「水をあげた」
///   showed no error, and relaunching the app still showed the same day count (expected either way, same calendar
///   day), so the UI alone could not tell; reading `ZPLANT.ZLASTWATERED` from `PlantStore.store` directly, before
///   and after the tap with a 3-second wait between, showed the exact same timestamp.
/// - `Store.updateNote(plant:note:)`: `insert`s the parameter, then mutates it (confirmed earlier,
///   `~/local-factory-evidence-20261224/candidate2-demo-20261226/RESULTS.md`, stage 2 of 3: both notes came back
///   empty after save).
/// - `EditPlantSheet`'s 「保存」 button (`Views/EditPlantSheet.swift`): mutates `plant` — a view's own stored
///   property, set from its initializer, never a function parameter at all — with **no** `insert` call whatsoever.
///   Editing a plant's name through the sheet showed the new name on screen at once (the same in-memory `Plant`
///   object SwiftUI already holds), but `ZPLANT.ZNAME` read directly from `PlantStore.store` after tapping 「保存」
///   still held the old name. The screen was telling a story the database did not agree with.
public enum PerCallContextMutateCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, contextName: String, identifierName: String, property: String

        var message: String {
            "ここで作った `\(contextName) = ModelContext(...)` の中で `\(identifierName)` の `\(property)` を書き換えていますが、"
                + "`\(identifierName)` はこの `\(contextName)` が読み込んだものでも作ったものでもありません(渡された値か、外側で保持しているものです)。"
                + "ビルドもテストも通り、画面にエラーは出ず、画面上は書き換わって見えますが、実際には保存されません。"
                + "`\(identifierName)` を渡した側のcontextで書き換えるか、`\(contextName)` 自身が `\(identifierName)` をfetchしてから、その結果を書き換えてください。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.ranges(#"\b(?:let|var)\s+(\w+)\s*=\s*ModelContext\s*\("#).compactMap { found -> Finding? in
                let contextName = source.code.substring(with: found.range(at: 1))
                guard let block = Self.enclosingBlock(source, containing: found.range.location),
                      source.matches(#"\b"# + contextName + #"\.save\s*\("#, in: block)
                else { return nil }
                let locals = Set(source.ranges(#"\b(?:let|var|for)\s+(\w+)\b"#, in: block).map { source.code.substring(with: $0.range(at: 1)) })
                for mutation in source.ranges(#"\b(\w+)\.(\w+)\s*=(?!=)"#, in: block) {
                    let identifier = source.code.substring(with: mutation.range(at: 1))
                    guard identifier != contextName, !locals.contains(identifier) else { continue }
                    return Finding(path: file.path, line: source.line(of: mutation.range.location),
                                    contextName: contextName, identifierName: identifier, property: source.code.substring(with: mutation.range(at: 2)))
                }
                return nil
            }
        }
    }

    /// The nearest `{ … }` that actually contains `position` — found by walking backward through candidate opening
    /// braces and confirming each one's own matched block really encloses it (a brace closer by text position is
    /// not necessarily the enclosing one, once nested blocks are in play).
    static func enclosingBlock(_ source: SwiftOutline, containing position: Int) -> Range<Int>? {
        var searchEnd = position
        while searchEnd > 0 {
            guard let openIndex = Self.previousOpenBrace(source, before: searchEnd) else { return nil }
            if let block = source.block(at: openIndex), block.contains(position) { return block }
            searchEnd = openIndex
        }
        return nil
    }

    private static func previousOpenBrace(_ source: SwiftOutline, before index: Int) -> Int? {
        var cursor = index - 1
        while cursor >= 0 {
            if source.character(cursor) == "{" { return cursor }
            cursor -= 1
        }
        return nil
    }
}
