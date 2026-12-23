import Foundation
@testable import HarnessCore
import Testing
@testable import HarnessApp

/// 2026-12-23: 「ここの文字を矢印の所に動かして」 needed one file. A plan had to name two, so the second was the screen that opens
/// the sheet, with a reason made up for it, and the sheet came out half as high.
@MainActor
struct OneFilePlanTests {
    private func plan(_ files: String) throws -> ArtifactCreationPlan {
        try ArtifactPlanResponseParser.plan(from: #"{"files":["# + files + "]}", instruction: "文字を動かして",
                                            existingPaths: ["App/AddSheet.swift", "App/ContentView.swift"])
    }

    @Test func theModelMayAnswerWithOneFile() throws {
        let encoded = try JSONEncoder().encode(InferenceJSONSchema(.artifactPlan))
        let root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let files = try #require((root["properties"] as? [String: Any])?["files"] as? [String: Any])
        #expect(files["minItems"] as? Int == 1)
        #expect(files["maxItems"] as? Int == ArtifactCreationPlan.maximumTargets)
        let asked = try ArtifactPlanPromptBuilder.messages(instruction: "文字を動かして", existingPaths: ["App/AddSheet.swift"])
        #expect(asked[0].content.contains("1〜8ファイルの計画"))
    }

    @Test func oneFileIsAPlanAndNoneIsNot() throws {
        let one = try plan(#"{"path":"App/AddSheet.swift","instruction":"文字をスライダーの上へ"}"#)
        #expect(one.targets.map(\.relativePath) == ["App/AddSheet.swift"])
        #expect(throws: ArtifactPlanInferenceError.targetCount) { try plan("") }
    }

    @Test func aRunOfOneFileEndsAndLeavesTheOthersAlone() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": ["""
        <<<<<<< いま
        let first = 1
        =======
        let first = 2
        >>>>>>> 変更後
        """]], checked: ["OK"])
        #expect(run.good == true)
        #expect(run.reports.last == "できました。ビルドとテストに合格しました(保存 1 件、修正 0 回)。")
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
        #expect(run.text("Second.swift") == "let second = 1\n")
        #expect(await run.model.instructions(for: "Second.swift").isEmpty)
    }
}
