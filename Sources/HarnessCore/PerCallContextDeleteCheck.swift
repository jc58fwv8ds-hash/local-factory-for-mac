import Foundation

/// A function makes its own `ModelContext` and deletes one of its own parameters through it, never a value this same
/// context fetched or inserted. SwiftData's delete only works reliably within the context that already tracks the
/// object; a parameter handed in from elsewhere (almost always another context, since the common shape is a `Store`
/// whose other methods — including the one that supplied this parameter — each make their own context too) is not
/// tracked here, so the delete silently does nothing and `try? context.save()` swallows the resulting error.
/// 2026-12-26, redo-26 (real iOS Simulator run, `Store.delete(plant:)`): swiping a row's confirmed delete path worked;
/// the duplicate, unconfirmed swipe (DuplicateSwipeActionCheck's own finding) called this `delete(plant:)` directly —
/// the row vanished from the list at once with no confirmation, which read as a successful, silent delete, but
/// relaunching the app brought the same plant straight back. The delete never persisted at all.
public enum PerCallContextDeleteCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, functionName: String, contextName: String, parameterName: String

        var message: String {
            "`\(functionName)` は自分で作った `\(contextName) = ModelContext(...)` で、引数 `\(parameterName)` をそのまま `\(contextName).delete(\(parameterName))` へ渡しています。"
                + "`\(parameterName)` はこの `\(contextName)` が読み込んだものでも挿入したものでもないので、削除が実際には効かず、"
                + "`try? \(contextName).save()` がその失敗を飲み込みます。ビルドもテストも通り、画面からは消えて見えますが、次に起動すると元に戻ります。"
                + "`\(parameterName)` を削除する前に `\(contextName).insert(\(parameterName))` するか、`\(parameterName)` を渡した側のcontextで削除してください。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.ranges(#"\bfunc\s+(\w+)\s*\(([^)]*)\)[^{}]*\{"#).compactMap { found -> Finding? in
                guard let body = source.block(at: found.range.upperBound - 1) else { return nil }
                let name = source.code.substring(with: found.range(at: 1))
                let parameters = Self.parameterNames(source.code.substring(with: found.range(at: 2)))
                guard !parameters.isEmpty,
                      let contextDecl = source.ranges(#"\b(?:let|var)\s+(\w+)\s*=\s*ModelContext\s*\("#, in: body).first
                else { return nil }
                let contextName = source.code.substring(with: contextDecl.range(at: 1))
                guard let delete = source.ranges(#"\b"# + contextName + #"\.delete\s*\(\s*(\w+)\s*\)"#, in: body).first,
                      parameters.contains(source.code.substring(with: delete.range(at: 1))),
                      !source.matches(#"\b"# + contextName + #"\.(fetch|insert)\s*\("#, in: body.lowerBound..<delete.range.location)
                else { return nil }
                return Finding(path: file.path, line: source.line(of: delete.range.location), functionName: name,
                               contextName: contextName, parameterName: source.code.substring(with: delete.range(at: 1)))
            }
        }
    }

    /// The internal name of each parameter (the one used in the body): the last identifier before `:`, so both
    /// `plant: Plant` and `for plant: Plant` resolve to `plant`.
    static func parameterNames(_ text: String) -> Set<String> {
        let source = SwiftOutline(path: "", text: text)
        return Set(source.ranges(#"(\w+)\s*:"#).map { source.code.substring(with: $0.range(at: 1)) })
    }
}
