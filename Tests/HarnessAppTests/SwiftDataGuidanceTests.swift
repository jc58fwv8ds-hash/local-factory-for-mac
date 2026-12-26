import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26 (監督判断): the generated code's own per-call-ModelContext defect class (PerCallContextDeleteCheck,
/// PerCallContextMutateCheck — water/updateNote/EditPlantSheet's 保存 button, all confirmed real with a real iOS
/// Simulator run + a direct read of the installed app's own SwiftData store) is too broad a shape to make a
/// mechanical fix fully safe either, so a guidance line in the generation prompt as prevention, same mechanism as
/// AccessibilityGuidanceTests.
struct SwiftDataGuidanceTests {
    @Test func aNewSwiftFileIsToldAboutModelContext() throws {
        let messages = try FileEditPromptBuilder.creationMessages(relativePath: "Models/Plant.swift", instruction: "植物を管理する仕組みを作って")
        #expect(messages[0].content.contains("ModelContext"))
    }

    @Test func aNewNonSwiftFileIsNotToldAnything() throws {
        let messages = try FileEditPromptBuilder.creationMessages(relativePath: "config.json", instruction: "設定ファイルを作って")
        #expect(!messages[0].content.contains("ModelContext"))
    }

    @Test func editingASwiftFileIsToldAboutModelContext() throws {
        let messages = try FileEditPromptBuilder.messages(
            document: .init(relativePath: "Models/Plant.swift", content: "final class Store { func water(plant: Plant) {} }"),
            instruction: "水やりを記録する関数を足して"
        )
        #expect(messages[0].content.contains("ModelContext"))
    }

    @Test func editingANonSwiftFileIsNotToldAnything() throws {
        let messages = try FileEditPromptBuilder.messages(document: .init(relativePath: "README.md", content: "# x"), instruction: "説明を足して")
        #expect(!messages[0].content.contains("ModelContext"))
    }
}
