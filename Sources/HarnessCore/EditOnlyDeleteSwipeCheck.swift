import Foundation

/// A swipe-to-delete button whose label and role say 削除/Delete but whose action only calls something that reads
/// as an edit, never a delete (2026-12-26, real-use test B: asked 「スワイプで削除できればいい」, the generated row's
/// `.swipeActions` destructive button, labelled 「削除」 with a trash icon, called `onEdit()` — pressing it opened
/// the edit sheet instead of deleting). Deliberately narrow: a swipe button that defers to a confirmation dialog
/// (`isDeleting = true`, no edit-sounding call at all) is ordinary, correct code and must not be flagged; only a
/// destructive, 削除-labelled button whose action calls something edit-sounding AND calls nothing delete/remove/
/// destroy-sounding is reported. Checked against 35 real historical forms of this exact row (one real incident,
/// the rest correct) before being wired in: only the one real incident matched.
public enum EditOnlyDeleteSwipeCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int

        var message: String {
            "`.swipeActions` の中の、ラベルが「削除」で `role: .destructive` のボタンが、編集らしい呼び出し(`onEdit`など)しかせず、"
                + "削除・除去らしい呼び出しがありません。ビルドもテストも通りますが、押すと削除ではなく編集画面が開きます。"
                + "このボタンの中身を、実際に削除する呼び出し(モデルの削除・配列からの除去など)に変えてください。ほかの所は変えないでください。"
        }
    }

    // 2026-12-26, eden-clone-wt-96 (source read, confirmed): `on?` only makes the "n" optional, not the "on" prefix
    // itself, so "editPlant(" and "deletePlant(" (no "on") never matched either pattern — the opposite of a false
    // positive, but it meant a button that both opened an edit sheet by a plainly-named call and genuinely deleted
    // by another plainly-named call could still be flagged, since the real delete call went unrecognized. `(?:on)?`
    // makes the whole prefix optional, matching "onEdit("/"Edit(" alike (still requiring a `\b` before it, so
    // "credit(" is not "[Ee]dit(" by accident).
    private static let editLikeCall = #"\b(?:on)?[Ee]dit\w*\s*\("#
    private static let deleteLikeCall = #"\b(?:on)?[Dd]elete\w*\s*\(|\b(?:on)?[Rr]emove\w*\s*\(|\b(?:on)?[Dd]estroy\w*\s*\(|\.delete\s*\(|\.remove\w*\s*\("#

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file -> [Finding] in
            let source = SwiftOutline(path: file.path, text: file.text)
            return source.swipes(in: 0..<source.count).flatMap { swipe in
                source.destructiveButtons(in: swipe).compactMap { button -> Finding? in
                    // The label sits inside a string literal ("削除"), which the outline's `code` blanks out for
                    // every other check here; read the button's own written text instead, the same tradeoff
                    // DirectStoreAccessCheck takes for a SQL statement inside a string literal.
                    let written = source.written(in: button)
                    guard written.contains("削除") || written.range(of: "Delete", options: .caseInsensitive) != nil,
                          source.matches(editLikeCall, in: button),
                          !source.matches(deleteLikeCall, in: button) else { return nil }
                    return Finding(path: file.path, line: source.line(of: button.lowerBound))
                }
            }
        }
    }
}
