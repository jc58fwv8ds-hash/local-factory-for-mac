import Foundation

/// A row view that already defines its own `.swipeActions` (through an `onDelete`/`onEdit`-style callback) gets a second,
/// independent `.swipeActions` stacked on top of it where it is used. SwiftUI does not guarantee which of the two a swipe
/// actually reaches, and the second one is written without seeing the first, so it is free to skip something the first
/// has (most often a confirmation before deleting).
/// 2026-12-26, redo-26 (eden-clone-wt-96, real-use evidence): `PlantRowView` already called `onDelete(plant)` from its own
/// `.swipeActions(edge: .trailing)`, which the parent wired to a confirmation dialog — correct on its own. A later step
/// wrapped the same `PlantRowView(...)` call with its own `.swipeActions(edge: .trailing)` calling `store.delete(plant:)`
/// directly, no confirmation, alongside the untouched first one. Build and tests passed; which one fires on a real swipe
/// was never confirmed (code-read only).
public enum DuplicateSwipeActionCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int, viewName: String

        var message: String {
            "`\(viewName)` はすでに自分の中で `.swipeActions` を使っています。ここではそれに加えて、この行にも `.swipeActions` が付いています。"
                + "スワイプしたときにどちらが実際に効くかはSwiftUIの重複した `.swipeActions` の扱いに依存し保証されず、"
                + "特にこちらが確認なしで削除などをすると、確認を経ない削除の経路が増えます。"
                + "ここの `.swipeActions` は外し、`\(viewName)` に渡すコールバック（onDelete など）だけで済ませてください。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        let outlines = files.map { SwiftOutline(path: $0.path, text: $0.text) }
        let selfSwiping = Set(outlines.flatMap { source in
            source.views.filter { !source.swipes(in: $0.body).isEmpty }.map(\.name)
        })
        guard !selfSwiping.isEmpty else { return [] }
        return outlines.flatMap { source in
            selfSwiping.flatMap { name in
                source.blocks(of: [name], in: 0..<source.count).compactMap { use -> Finding? in
                    guard source.modifiers(after: use.upperBound).contains(where: { source.name(of: $0) == ".swipeActions" })
                    else { return nil }
                    return Finding(path: source.path, line: source.line(of: use.lowerBound), viewName: name)
                }
            }
        }
    }
}
