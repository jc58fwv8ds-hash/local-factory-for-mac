import Foundation

/// Somewhere makes its own `ModelContext` and deletes a value this same context never fetched or created — a
/// function's own parameter, a view's own stored property, anything from outside this one block. SwiftData's
/// delete only works reliably within the context that already tracks the object; a value handed in from
/// elsewhere (almost always another context, since the common shape is a `Store` whose other methods each make
/// their own context too) is not tracked here, so the delete silently does nothing and `try? context.save()`
/// swallows the resulting error.
/// 2026-12-26, redo-26 (real iOS Simulator run, `Store.delete(plant:)`): swiping a row's confirmed delete path worked;
/// the duplicate, unconfirmed swipe (DuplicateSwipeActionCheck's own finding) called this `delete(plant:)` directly —
/// the row vanished from the list at once with no confirmation, which read as a successful, silent delete, but
/// relaunching the app brought the same plant straight back. The delete never persisted at all.
/// 2026-12-26, same evidence, the suggested fix itself verified before it went into the message below (a dedicated,
/// since-deleted Simulator + a direct read of the installed app's own SwiftData store, both ways): adding
/// `context.insert(plant)` before the delete does **not** help — the row was still in `PlantStore.store` after a
/// delete through the fixed code. Fetching the same id through this context first, and deleting *that* result,
/// does — the row was really gone from the database afterward. Only the verified form is in the message, and the
/// check itself no longer treats a preceding `insert` as safe (it originally did, matching an unverified guess
/// about the fix; `PerCallContextMutateCheck`'s own confirmation that `insert` never helps, on a different
/// operation, prompted re-checking this one directly instead of assuming the two behaved alike).
public enum PerCallContextDeleteCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, contextName: String, identifierName: String

        var message: String {
            "ここで作った `\(contextName) = ModelContext(...)` で `\(contextName).delete(\(identifierName))` していますが、"
                + "`\(identifierName)` はこの `\(contextName)` が読み込んだものでも作ったものでもありません(渡された値か、外側で保持しているものです)。"
                + "削除が実際には効かず、`try? \(contextName).save()` がその失敗を飲み込みます。ビルドもテストも通り、画面からは消えて見えますが、次に起動すると元に戻ります。"
                + "削除する前に `\(identifierName)` のidで `\(contextName)` 自身からもう一度fetchし直し、その結果を削除するか、`\(identifierName)` を渡した側のcontextで削除してください"
                + "(`\(contextName).insert(\(identifierName))` してから削除しても保存されません)。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.ranges(#"\b(?:let|var)\s+(\w+)\s*=\s*ModelContext\s*\("#).compactMap { found -> Finding? in
                let contextName = source.code.substring(with: found.range(at: 1))
                guard let block = PerCallContextMutateCheck.enclosingBlock(source, containing: found.range.location) else { return nil }
                let locals = Set(source.ranges(#"\b(?:let|var|for)\s+(\w+)\b"#, in: block).map { source.code.substring(with: $0.range(at: 1)) })
                guard let delete = source.ranges(#"\b"# + contextName + #"\.delete\s*\(\s*(\w+)\s*\)"#, in: block).first else { return nil }
                let identifier = source.code.substring(with: delete.range(at: 1))
                guard identifier != contextName, !locals.contains(identifier) else { return nil }
                return Finding(path: file.path, line: source.line(of: delete.range.location), contextName: contextName, identifierName: identifier)
            }
        }
    }
}
