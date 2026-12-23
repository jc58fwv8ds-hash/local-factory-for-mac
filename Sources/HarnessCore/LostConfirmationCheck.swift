import Foundation

/// 「削除しますか？」 that no iPhone ever asks: a list takes a row away as soon as its swipe button with `role: .destructive`
/// is pressed, and a question that hangs on that row goes with it; one inside `.swipeActions` is not shown at all.
/// 2026-12-23: 「植物を一覧から削除できるように。削除の前に確認を」 built, passed its tests, was reported as 「できました」, and nothing
/// could be deleted: the row went away unasked and was back at the next start. Measured on iOS 27 with ten forms of the code.
/// Not seen here: a question in the row's own view with the swipe where that view is used.
public enum LostConfirmationCheck {
    public static func diagnostics(rootURL: URL) -> [BuildFailureDiagnostic] {
        findings(in: SwiftOutline.iPhoneFiles(under: rootURL)).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, line: Int
        /// The question stands inside `.swipeActions`; otherwise it hangs on the row that goes away.
        let isInside: Bool

        var message: String {
            let effect = "ビルドもテストも通りますが、iPhone では確認が一度も出ず、何も削除できません。"
            let button = "`.swipeActions` の中のボタンから `role: .destructive` を外し、代わりに `.tint(.red)` を付けてください。"
            let rest = "確認の中の削除ボタンは `role: .destructive` のままにし、ほかの所は変えないでください。"
            return isInside
                ? "`.swipeActions` の中に確認（.confirmationDialog や .alert）が付いています。" + effect
                    + "確認を `.swipeActions { … }` の外へ出し、そのすぐ後ろに、同じ行の修飾子として付けてください。" + button + rest
                : "確認（.confirmationDialog や .alert）が、`role: .destructive` のスワイプボタンを押すと消える行に付いています。" + effect + button + rest
        }
    }

    static func findings(in files: [(path: String, text: String)]) -> [Finding] {
        files.flatMap { file in
            let source = SwiftOutline(path: file.path, text: file.text)
            let confirmations = source.confirmations(in: 0..<source.count)
            return source.swipes(in: 0..<source.count).compactMap { swipe -> Finding? in
                let isInside = confirmations.contains { swipe.contains($0.lowerBound) }
                guard isInside || confirmations.contains(where: { isLost($0, with: swipe, in: source) }) else { return nil }
                return Finding(path: file.path, line: source.line(of: swipe.lowerBound), isInside: isInside)
            }
        }
    }

    /// The swiped button asks this very question, and the question hangs on the row that the button takes away.
    private static func isLost(_ confirmation: Range<Int>, with swipe: Range<Int>, in source: SwiftOutline) -> Bool {
        guard source.areOnOneView(confirmation, swipe) else { return false }
        let asks = source.destructiveButtons(in: swipe).reduce(into: Set<String>()) { $0.formUnion(source.assigned(in: $1)) }
        return asks.contains { source.matches("\\b\($0)\\b", in: confirmation) }
    }
}
