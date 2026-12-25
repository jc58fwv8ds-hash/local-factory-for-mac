import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26 (P3, 監督判断): no detector for a toolbar button missing an accessibility identifier — too broad a
/// shape to flag without false positives on ordinary SwiftUI — so a guidance line in the generation prompt instead.
struct AccessibilityGuidanceTests {
    @Test func aNewSwiftFileIsToldToAddIdentifiers() throws {
        let messages = try FileEditPromptBuilder.creationMessages(relativePath: "App/AddSheet.swift", instruction: "追加シートを作って")
        #expect(messages[0].content.contains("accessibilityIdentifier"))
    }

    @Test func aNewNonSwiftFileIsNotToldAnything() throws {
        let messages = try FileEditPromptBuilder.creationMessages(relativePath: "config.json", instruction: "設定ファイルを作って")
        #expect(!messages[0].content.contains("accessibilityIdentifier"))
    }

    @Test func editingASwiftFileIsToldToAddIdentifiers() throws {
        let messages = try FileEditPromptBuilder.messages(
            document: .init(relativePath: "App/AddSheet.swift", content: "struct AddSheet: View { var body: some View { Text(\"x\") } }"),
            instruction: "確定ボタンを足して"
        )
        #expect(messages[0].content.contains("accessibilityIdentifier"))
    }

    @Test func editingANonSwiftFileIsNotToldAnything() throws {
        let messages = try FileEditPromptBuilder.messages(document: .init(relativePath: "README.md", content: "# x"), instruction: "説明を足して")
        #expect(!messages[0].content.contains("accessibilityIdentifier"))
    }
}
