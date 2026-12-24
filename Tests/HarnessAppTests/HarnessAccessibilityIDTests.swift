import Foundation
import Testing
@testable import HarnessApp

/// 書き込み先を選ぶ: a candidate's identifier does not depend on its name, which repeats elsewhere in the
/// same window and cannot tell two candidates of the same name apart (2026-12-24).
struct HarnessAccessibilityIDTests {
    @Test func aCandidateIsFoundByIdNotByItsNameWhichMayRepeat() {
        let a = UUID(), b = UUID()
        let idA = HarnessAccessibilityID.chatAutopilotCandidate(a), idB = HarnessAccessibilityID.chatAutopilotCandidate(b)
        #expect(idA != idB)
        #expect(idA == HarnessAccessibilityID.chatAutopilotCandidate(a))
        #expect(idA.hasPrefix("harness.chat-autopilot.candidate."))
        #expect(idA == idA.lowercased())
    }
}
