import Foundation
import Testing
@testable import HarnessApp

/// 2026-12-25, real-use test ④4a: a model server that went away and came back inside a single request said nothing at
/// all - the next normal "…を作りました。" gave no sign anything had happened. `askAI()` reading `ModelRecoveryNotice`
/// after each generation (`FileChangeSession+Generation.swift`) is how this is said without changing anything about
/// how Rem5Server/BackburnerServer themselves start, retry or recover. One suite, serialized: `ModelRecoveryNotice.shared`
/// is a single global, and these tests would otherwise race each other for it.
@MainActor
@Suite(.serialized) struct ModelRecoveryNoticeTests {
    private static let first = "<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"
    private static let second = "<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"

    @Test func oneIncidentIsRememberedUntilTaken() async {
        _ = await ModelRecoveryNotice.shared.take()   // clear any stray state
        #expect(await ModelRecoveryNotice.shared.take() == nil)
        await ModelRecoveryNotice.shared.record("Qwen4(rem5)")
        #expect(await ModelRecoveryNotice.shared.take()?.contains("Qwen4(rem5)") == true)
        #expect(await ModelRecoveryNotice.shared.take() == nil)   // consumed once
    }

    @Test func aSecondRecordBeforeItIsTakenDoesNotReplaceTheFirst() async {
        _ = await ModelRecoveryNotice.shared.take()
        await ModelRecoveryNotice.shared.record("Backburner")
        await ModelRecoveryNotice.shared.record("Qwen4(rem5)")
        #expect(await ModelRecoveryNotice.shared.take()?.contains("Backburner") == true)
    }

    /// A real-looking identifier (not "scripted"): askAI() skips the check for the test suite's own stand-in model
    /// specifically so the hundreds of unrelated ScriptedRun-based tests elsewhere can never race for this one global.
    @Test func aPendingRecoveryIsReportedOnceAndOnlyOnce() async throws {
        _ = await ModelRecoveryNotice.shared.take()
        await ModelRecoveryNotice.shared.record("Qwen4(rem5)")
        let run = try await ScriptedRun(written: ["First.swift": [Self.first], "Second.swift": [Self.second]], checked: ["OK", "OK"],
                                        modelIdentifier: "rem5:/m/q.gguf")
        #expect(run.good == true, "\(run.reports)")
        #expect(run.reports.contains { $0.contains("モデル(Qwen4(rem5))が一度止まったので、起動し直して続けます。") }, "\(run.reports)")
        // Said once: the second file's own generation call finds nothing left to take.
        #expect(run.reports.filter { $0.contains("一度止まったので") }.count == 1, "\(run.reports)")
    }

    @Test func noPendingRecoveryMeansNoLine() async throws {
        _ = await ModelRecoveryNotice.shared.take()
        let run = try await ScriptedRun(written: ["First.swift": [Self.first], "Second.swift": [Self.second]], checked: ["OK", "OK"],
                                        modelIdentifier: "rem5:/m/q.gguf")
        #expect(run.good == true, "\(run.reports)")
        #expect(!run.reports.contains { $0.contains("一度止まったので") }, "\(run.reports)")
    }

    /// The test suite's own "scripted" stand-in model is never checked, so it cannot race with the two tests above.
    @Test func theScriptedTestModelNeverConsumesSomeoneElsesNotice() async throws {
        await ModelRecoveryNotice.shared.record("someone-else")
        let run = try await ScriptedRun(written: ["First.swift": [Self.first], "Second.swift": [Self.second]], checked: ["OK", "OK"])
        #expect(run.good == true, "\(run.reports)")
        #expect(!run.reports.contains { $0.contains("一度止まったので") }, "\(run.reports)")
        #expect(await ModelRecoveryNotice.shared.take()?.contains("someone-else") == true)   // still there, untouched
    }
}
