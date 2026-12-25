import Foundation

/// `.onLongPressGesture { … }` and `.contextMenu { … }` on the same view: on iPhone the long press is taken by
/// `.contextMenu` (it shows its menu), and `.onLongPressGesture`'s own closure never runs (2026-12-26, real-use
/// test B: 「植物を長押ししたときに…削除や編集ができたほうがいい」 → B「長押しで編集シートを開きたい」, and the generated row carried
/// both `.onLongPressGesture { onEdit() }` and a `.contextMenu` with its own 編集/削除 buttons — the plain long
/// press opened the context menu, never the edit sheet directly). Builds and tests pass; only pressing and holding
/// the row on a real device or simulator shows which one actually runs.
public enum DeadLongPressGestureCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int

        var message: String {
            "同じ部品(View)に `.onLongPressGesture` と `.contextMenu` が両方付いています。"
                + "ビルドもテストも通りますが、iPhone では長押しを `.contextMenu` が受け取り、`.onLongPressGesture` の中身は実行されません。"
                + "長押しで直接それを行いたいなら `.contextMenu` を外し、メニューを見せたいなら `.onLongPressGesture` を外してください。ほかの所は変えないでください。"
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            let menus = source.contextMenus(in: 0..<source.count)
            return source.longPresses(in: 0..<source.count).compactMap { press in
                guard menus.contains(where: { source.areOnOneView(press, $0) }) else { return nil }
                return Finding(path: file.path, line: source.line(of: press.lowerBound))
            }
        }
    }
}
