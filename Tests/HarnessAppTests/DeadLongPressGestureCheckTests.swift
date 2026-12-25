import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-26, real-use test B (eval/real-use-20261223/EDEN-RESULT-20261226.md): asked 「長押ししたときに…編集シートを
/// 開きたい」, `PlantRowView` carried both `.onLongPressGesture { onEdit() }` and a `.contextMenu`; the long press
/// opened the context menu, never the edit sheet. Built and tested green; only pressing and holding on a real
/// device showed which one actually ran.
@Suite struct DeadLongPressGestureCheckTests {
    private static let longPress = ".onLongPressGesture {\n            onEdit()\n        }"
    private static let menu = ".contextMenu {\n            Button(\"編集\", systemImage: \"pencil\", action: onEdit)\n            Button(\"削除\", systemImage: \"trash\", role: .destructive, action: onEdit)\n        }"

    private func row(_ modifiers: String...) -> String {
        """
        struct PlantRowView: View {
            let plant: Plant
            let onEdit: () -> Void
            var body: some View {
                HStack { Text(plant.title) }
                    .padding()
        \(modifiers.map { "        " + $0 }.joined(separator: "\n"))
            }
        }
        """
    }

    private func found(_ text: String) -> [DeadLongPressGestureCheck.Finding] { DeadLongPressGestureCheck.findings(in: [("Row.swift", text)]) }

    /// The real-use incident's own shape, in its real order.
    @Test func theIncidentItselfIsFound() throws {
        let found = try #require(found(row(Self.longPress, Self.menu)).first)
        #expect(found.path == "Row.swift" && found.line == 7)
        #expect(found.message.contains(".onLongPressGesture") && found.message.contains(".contextMenu"))
    }

    /// The same, the other way around: either order on the chain is the same dead gesture.
    @Test func theOppositeOrderIsFoundTheSameWay() {
        #expect(found(row(Self.menu, Self.longPress)).count == 1)
    }

    /// `.contextMenu` alone (no long-press handler to shadow) is ordinary, correct code.
    @Test func contextMenuAloneIsNotFlagged() {
        #expect(found(row(Self.menu)).isEmpty)
    }

    /// `.onLongPressGesture` alone (no menu to take the gesture first) really does run.
    @Test func longPressAloneIsNotFlagged() {
        #expect(found(row(Self.longPress)).isEmpty)
    }

    /// The two gestures on separate, unrelated views are not a conflict: each view keeps its own long press.
    @Test func theSameFileWithTheTwoGesturesOnDifferentViewsIsNotFlagged() {
        let text = """
        struct PlantRowView: View {
            var body: some View { HStack {}.padding()\n\(Self.longPress) }
        }
        struct OtherRowView: View {
            var body: some View { HStack {}.padding()\n\(Self.menu) }
        }
        """
        #expect(found(text).isEmpty)
    }

    /// `.contextMenu(menuItems:)`'s parenthesis form is the same risk as the trailing-closure form.
    @Test func theParenthesisFormOfContextMenuIsFoundTheSameWay() {
        let parenthesisMenu = ".contextMenu(menuItems: { Button(\"編集\", action: onEdit) })"
        #expect(found(row(Self.longPress, parenthesisMenu)).count == 1)
    }
}
