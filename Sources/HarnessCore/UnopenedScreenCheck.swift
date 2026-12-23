import Foundation

/// A screen that was written and that nothing opens (2026-12-24: 「植物ごとにメモを書けるように」 got an `EditPlantSheet` with a
/// field for the memo; it built, the tests passed, the run said 「できました」, and nobody could write a memo for a plant that was
/// already there). Only a view that is a screen of its own counts: one that closes itself, has a stack or a title.
public enum UnopenedScreenCheck {
    /// Only screens of the files this run wrote that were not there before. Each is told at the file that ought to open it:
    /// a repair changes the file it is told at, and nothing else.
    public static func diagnostics(rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        let old = savedFiles.compactMap { path in before(path).map { SwiftOutline(path: path, text: $0) } }
        let known = Set(old.flatMap(\.views).map(\.name))
        return findings(in: SwiftOutline.iPhoneFiles(under: rootURL), written: savedFiles).filter { !known.contains($0.screen) }
            .map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.opener, line: nil, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let screen: String, path: String
        /// What it is made with: 「plant: Plant」.
        let needs: [String]
        let opener: String

        var message: String {
            "画面 `\(screen)`（\((path as NSString).lastPathComponent)）を開く所が、アプリのどこにもありません。"
                + "ビルドもテストも通りますが、使う人はこの画面にたどり着けません。"
                + "このファイルの画面に、`\(screen)(\(needs.joined(separator: ", ")))` を開く操作（行やボタンを押すなど）と、"
                + "それを出す `.sheet` か `.navigationDestination` を足してください。"
                + "今ある操作、言葉、見た目は変えないでください。`\(screen)` はもうあるので、作り直さないでください。"
        }
    }

    static func findings(in files: [(path: String, text: String)], written: [String]) -> [Finding] {
        let sources = files.map { SwiftOutline(path: $0.path, text: $0.text) }
        return sources.filter { written.contains($0.path) }.flatMap(\.views).filter { screen in
            isScreen(screen) && !sources.contains { source in
                source.mentions(of: screen.name).contains { source.path != screen.source.path || !screen.body.contains($0) }
            }
        }.map { screen in
            let needs = screen.source.needs(of: screen)
            return Finding(screen: screen.name, path: screen.source.path, needs: needs, opener: opener(of: screen, needs: needs, in: sources))
        }
    }

    private static func isScreen(_ view: SwiftOutline.View) -> Bool {
        view.source.matches(#"\\\.(dismiss|presentationMode)\b|\bNavigation(Stack|View|SplitView)\b|\.navigationTitle\s*\("#, in: view.body)
    }

    /// The file whose screens open others already, know what the new screen is about and show a list of it.
    private static func opener(of screen: SwiftOutline.View, needs: [String], in sources: [SwiftOutline]) -> String {
        let types = needs.compactMap { $0.components(separatedBy: ": ").last }.filter { $0.range(of: #"^[A-Z]\w*$"#, options: .regularExpression) != nil }
        func fits(_ source: SwiftOutline) -> Int {
            source.views.filter { $0.name != screen.name }.map { view in
                func has(_ pattern: String) -> Bool { source.matches(pattern, in: view.body) }
                return 1 + (has(#"\.(sheet|fullScreenCover|navigationDestination)\s*\(|\bNavigationLink\b"#) ? 4 : 0)
                    + (types.contains { has("\\b\($0)\\b") } ? 2 : 0) + (has(#"\b(List|ForEach)\b"#) ? 1 : 0)
            }.max() ?? 0
        }
        let best = sources.map { (path: $0.path, fits: fits($0)) }.reduce((path: screen.source.path, fits: 0)) { $1.fits > $0.fits ? $1 : $0 }
        return best.path
    }
}

private extension SwiftOutline {
    /// Where the app names a type, without its own declaration, its extensions and the previews that only Xcode shows.
    func mentions(of type: String) -> [Int] {
        let previews = calls(#"#Preview\s*(?=[({])"#, in: 0..<count)
            + ranges(#"\bstruct\s+\w+\s*:\s*PreviewProvider\b[^{}]*\{"#).compactMap { block(at: $0.range.upperBound - 1) }
        return ranges("(?<!struct\\s)(?<!extension\\s)\\b\(type)\\b").map(\.range.location).filter { place in
            !previews.contains { $0.contains(place) }
        }
    }

    /// The properties a view does not give itself a value for.
    func needs(of view: View) -> [String] {
        var inner: [Range<Int>] = [], index = view.body.lowerBound + 1
        while index < view.body.upperBound {
            if character(index) == "{", let block = block(at: index) { inner.append(block); index = block.upperBound } else { index += 1 }
        }
        return ranges(#"(?m)^[ \t]*((?:@(?:Bindable|Binding|ObservedObject)\s+)?(?:let|var))\s+(\w+)\s*:\s*([^={}\n]+?)[ \t]*$"#, in: view.body)
            .filter { found in !inner.contains { $0.contains(found.range.location) } }
            .map { found in
                let type = code.substring(with: found.range(at: 3))
                return code.substring(with: found.range(at: 2)) + ": " + (code.substring(with: found.range(at: 1)).hasPrefix("@Binding") ? "Binding<\(type)>" : type)
            }
    }
}
