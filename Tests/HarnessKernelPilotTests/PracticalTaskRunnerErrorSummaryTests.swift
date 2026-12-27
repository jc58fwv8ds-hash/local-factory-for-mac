import Foundation
import HarnessCore
import Testing
@testable import HarnessKernelPilot

/// `summary["error"]` in --practical-install/--practical-new-app's summary.json (2026-12-28, 監督 instruction):
/// previously always `String(describing: error)`, which for `PhysicalDeviceServiceError` (a `LocalizedError`)
/// produced the raw enum dump ("buildFailed(HarnessCore.PhysicalDeviceBuildFailure.provisioningFailed,
/// rawLog: Optional("..."))") instead of the readable errorDescription the GUI already shows -- and, before the
/// 2026-12-27 fix, could even make the preflight note harder to spot inside that dump. `errorSummaryText`
/// prefers `LocalizedError.errorDescription` when the thrown error offers one, but must NOT regress the other
/// error types this same catch block can see, which is what these tests pin down.
struct PracticalTaskRunnerErrorSummaryTests {
    @Test func prefersLocalizedErrorDescriptionWhenAvailable() {
        let error = PhysicalDeviceServiceError.buildFailed(.provisioningFailed, rawLog: "[事前診断] 11件 / xcodebuild output")
        let text = PracticalTaskRunner.errorSummaryText(error)
        #expect(text.contains("[事前診断] 11件"))
        #expect(text == error.errorDescription)
        #expect(!text.contains("Optional("), "must not leak Swift's raw enum dump once a clean description exists")
    }

    @Test func fallsBackToCustomStringConvertibleWhenNotALocalizedError() {
        // PracticalTaskRunner.Failure is CustomStringConvertible only, not LocalizedError (deliberately, see its
        // own declaration) -- switching unconditionally to `.localizedDescription` would have replaced this
        // clean text with Foundation's generic NSError-bridged message instead.
        let error = PracticalTaskRunner.Failure.device("接続中のiPhoneが見つからない")
        #expect(PracticalTaskRunner.errorSummaryText(error) == "device: 接続中のiPhoneが見つからない")
    }

    @Test func fallsBackToPlainDescribingForAnErrorWithNeitherConformance() {
        struct Bare: Error {}
        #expect(PracticalTaskRunner.errorSummaryText(Bare()) == String(describing: Bare()))
    }
}
