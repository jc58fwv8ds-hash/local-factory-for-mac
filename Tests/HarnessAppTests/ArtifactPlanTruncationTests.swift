import Foundation
@testable import HarnessCore
import Testing

/// Eden B-3 (2026-12-26): a plan cut off mid-stream read as 「安全なJSONとして読み取れませんでした」, the same message a
/// genuinely wrong answer gets, which never told the person the model itself had stopped.
struct ArtifactPlanTruncationTests {
    @Test func anUnclosedBraceOrBracketLooksTruncated() {
        #expect(StructuredModelResponse.looksTruncated(#"{"files":[{"path":"A.swift","instruction":"直"#))
        #expect(StructuredModelResponse.looksTruncated(#"{"files":[{"path":"A.swift","instruction":"直す"}"#))
        #expect(!StructuredModelResponse.looksTruncated(#"{"files":[{"path":"A.swift","instruction":"直す"}]}"#))
    }

    @Test func braceLikeCharactersInsideAStringAreNotMiscounted() {
        // A complete, balanced JSON whose string content itself contains unmatched braces must not look truncated.
        #expect(!StructuredModelResponse.looksTruncated(#"{"files":[{"path":"A.swift","instruction":"中に { を書く"}]}"#))
    }

    @Test func anUnterminatedStringLooksTruncated() {
        #expect(StructuredModelResponse.looksTruncated(#"{"files":[{"path":"A.swift","instruction":"途中で切れた"#))
    }

    @Test func aPlanCutOffMidStreamIsToldApartFromAWrongAnswer() {
        let cutOff = #"{"files":[{"path":"App/AddSheet.swift","instruction":"既存の宣言（id"#
        #expect(throws: ArtifactPlanInferenceError.truncatedResponse) {
            try ArtifactPlanResponseParser.plan(from: cutOff, instruction: "直して", existingPaths: ["App/AddSheet.swift"])
        }
        let wrongButComplete = #"{"files":"not-an-array"}"#
        #expect(throws: ArtifactPlanInferenceError.invalidResponse) {
            try ArtifactPlanResponseParser.plan(from: wrongButComplete, instruction: "直して", existingPaths: ["App/AddSheet.swift"])
        }
    }
}
