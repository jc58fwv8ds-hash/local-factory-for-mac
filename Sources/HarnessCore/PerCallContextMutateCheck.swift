import Foundation

/// A function makes its own `ModelContext`, inserts one of its own parameters into it (in either order relative to
/// the mutation below), changes one of that parameter's properties, and saves — never a value this same context
/// fetched or created. SwiftData's save only persists a change made through the context that already tracks the
/// object; a parameter handed in from elsewhere (almost always another context, since the common shape is a `Store`
/// whose other methods each make their own context too) is not tracked here even after `insert`, so the change is
/// silently lost and `try? context.save()` swallows the resulting error.
/// 2026-12-26, redo-26 (real iOS Simulator run + direct SQLite read of the installed app's own store): confirmed on
/// `Store.water(plant:)` (`Models/Plant.swift`) — tapping 「水をあげた」 showed no error, and relaunching the app
/// still showed the same day count (expected either way, same calendar day), so the UI alone could not tell;
/// reading `ZPLANT.ZLASTWATERED` from the simulator's own `PlantStore.store` directly, before and after the tap
/// with a 3-second wait between, showed the exact same timestamp. The tap did nothing. This is the same defect
/// class `~/local-factory-evidence-20261224/candidate2-demo-20261226/RESULTS.md` found in `updateNote(plant:note:)`
/// (there `insert` came before the mutation; here `insert` comes after — both orders are equally broken), confirming
/// it as a repeating shape across this generated app's own Store methods, not a one-off.
public enum PerCallContextMutateCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, functionName: String, contextName: String, parameterName: String, property: String

        var message: String {
            "`\(functionName)` は自分で作った `\(contextName) = ModelContext(...)` の中で、引数 `\(parameterName)` の `\(property)` を書き換え、"
                + "`\(contextName).insert(\(parameterName))` もしていますが、`\(parameterName)` はこの `\(contextName)` が読み込んだものでも最初から作ったものでもありません。"
                + "ビルドもテストも通り、画面にエラーは出ませんが、この書き換えは実際には保存されません。"
                + "`\(parameterName)` を渡した側のcontextで書き換えるか、同じ`\(parameterName)`を保存全体で使い回すcontextへ変えてください。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.ranges(#"\bfunc\s+(\w+)\s*\(([^)]*)\)[^{}]*\{"#).compactMap { found -> Finding? in
                guard let body = source.block(at: found.range.upperBound - 1) else { return nil }
                let name = source.code.substring(with: found.range(at: 1))
                let parameters = PerCallContextDeleteCheck.parameterNames(source.code.substring(with: found.range(at: 2)))
                guard !parameters.isEmpty,
                      let contextDecl = source.ranges(#"\b(?:let|var)\s+(\w+)\s*=\s*ModelContext\s*\("#, in: body).first,
                      source.matches(#"\.save\s*\("#, in: body)
                else { return nil }
                let contextName = source.code.substring(with: contextDecl.range(at: 1))
                for parameter in parameters.sorted() {
                    guard source.matches(#"\b"# + contextName + #"\.insert\s*\(\s*"# + parameter + #"\s*\)"#, in: body),
                          let mutation = source.ranges(#"\b"# + parameter + #"\.(\w+)\s*=(?!=)"#, in: body).first
                    else { continue }
                    return Finding(path: file.path, line: source.line(of: mutation.range.location), functionName: name,
                                   contextName: contextName, parameterName: parameter, property: source.code.substring(with: mutation.range(at: 1)))
                }
                return nil
            }
        }
    }
}
