import Foundation

/// Buttons that no iPhone ever shows: a `.toolbar` is drawn by the NavigationStack around it, and a sheet starts without one.
/// 2026-12-23: a plant app's sheet 「植物を追加」 had its only 「追加」 button in such a toolbar. It built, passed its tests, was
/// reported as 「できました」, and not one plant could be registered. Found after a passing build, fixed like a build error.
public enum UnshownToolbarCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        guard isForIPhone(rootURL) else { return [] }   // on a Mac a sheet shows them by itself
        let files = TestFailureAnalyzer.swiftFiles(under: rootURL).filter { !$0.contains("Tests/") }.sorted().compactMap { path in
            (try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8)).map { (path, $0) }
        }
        return findings(in: files).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int
        /// The view that is opened; nil when the toolbar stands in the opening closure itself.
        let view: String?
        let buttons: [String]

        var message: String {
            let names = buttons.isEmpty ? "" : "（" + buttons.map { "「\($0)」" }.joined(separator: "、") + "）"
            let opened = view.map { "\($0) を" } ?? "画面を"
            return "ここで \(opened) NavigationStack なしで開いています。.toolbar のボタン\(names)と .navigationTitle は、NavigationStack の中でしか"
                + "画面に出ません。ビルドもテストも通りますが、iPhone ではボタンが見えず、押せません。"
                + "開く所を `NavigationStack { \(view.map { $0 + "(…)" } ?? "…") }` のように包んでください。ほかの所は変えないでください。"
        }
    }

    // MARK: - Reading the screens

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        let sources = files.map { SwiftOutline(path: $0.path, text: $0.text) }
        // A helper that puts what it is given into a NavigationStack: who uses it cannot be told from the names.
        guard !sources.contains(where: { $0.matches(#"NavigationStack\s*(\([^)]*\))?\s*\{\s*(self|content)\b"#) }) else { return [] }
        let views = sources.flatMap(\.views)
        let stacks = ["NavigationStack", "NavigationView", "NavigationSplitView"]
        let containers = Set(stacks + views.filter { view in stacks.contains { view.source.contains($0, in: view.body) } }.map(\.name))

        /// The buttons of a view that wait for a stack from outside; its own sheets are screens of their own.
        func waiting(_ name: String, seen: Set<String> = []) -> [String]? {
            guard !containers.contains(name), !seen.contains(name) else { return nil }
            var found: [String]?
            for view in views where view.name == name {
                let own = view.source.screens(in: view.body)
                if let buttons = buttons(in: view.source, view.body, leaving: own, seen: seen.union([name])) { found = (found ?? []) + buttons }
            }
            return found
        }
        func buttons(in source: SwiftOutline, _ range: Range<Int>, leaving inner: [Range<Int>], seen: Set<String>) -> [String]? {
            let covered = inner + source.blocks(of: containers, in: range)
            func isOpen(_ at: Int) -> Bool { !covered.contains { $0.contains(at) } }
            var found: [String]?
            for toolbar in source.toolbars(in: range) where isOpen(toolbar.lowerBound) {
                found = (found ?? []) + source.buttonNames(in: toolbar)
            }
            for (name, at) in source.uses(of: Set(views.map(\.name)), in: range) where isOpen(at) {
                if let more = waiting(name, seen: seen) { found = (found ?? []) + more }
            }
            return found
        }

        var result: [Finding] = []
        for source in sources {
            let screens = source.screens(in: 0..<source.count)
            for screen in screens {
                let inner = screens.filter { $0 != screen && screen.lowerBound < $0.lowerBound && $0.upperBound <= screen.upperBound }
                let covered = inner + source.blocks(of: containers, in: screen)
                guard let names = buttons(in: source, screen, leaving: inner, seen: []) else { continue }
                let opened = source.uses(of: Set(views.map(\.name)), in: screen).first { use in
                    !covered.contains { $0.contains(use.1) } && waiting(use.0) != nil
                }
                result.append(Finding(path: source.path, line: source.line(of: opened?.1 ?? screen.lowerBound), view: opened?.0,
                                      buttons: names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }))
            }
        }
        return result
    }

    static func isForIPhone(_ root: URL) -> Bool {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return entries.filter { $0.pathExtension == "xcodeproj" }.contains {
            (try? String(contentsOf: $0.appendingPathComponent("project.pbxproj"), encoding: .utf8))?.contains("IPHONEOS_DEPLOYMENT_TARGET") == true
        }
    }
}
