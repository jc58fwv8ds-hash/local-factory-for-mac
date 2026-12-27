import Foundation
import HarnessCore
import Testing

/// Fakes only, no real device: confirms the bounded sampling itself (2026-12-27,
/// eval/device-self-repair-live-20261227).
struct LaunchLivenessCheckTests {
    private func instantChecker(sampleCount: Int = 3) -> LaunchLivenessChecker {
        LaunchLivenessChecker(sampleCount: sampleCount, sampleInterval: .zero, sleep: { _ in })
    }

    @Test func aProcessPresentOnEverySampleIsReportedAlive() async {
        let checker = instantChecker()
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let calls = Calls()
        let alive = await checker.staysAlive {
            _ = await calls.next()
            return true
        }
        #expect(alive)
        #expect(await calls.count == 3, "all 3 samples must run when the process stays present")
    }

    @Test func aProcessNeverPresentIsCaughtOnTheFirstSample() async {
        let checker = instantChecker()
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let calls = Calls()
        let alive = await checker.staysAlive {
            _ = await calls.next()
            return false
        }
        #expect(!alive)
        #expect(await calls.count == 1, "an immediate absence must stop at the first sample, not burn the rest of the budget")
    }

    @Test func aProcessSeenOnceThenGoneIsAnEarlyExitNotASuccess() async {
        let checker = instantChecker(sampleCount: 3)
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let calls = Calls()
        let alive = await checker.staysAlive {
            let n = await calls.next()
            return n == 1 // present on the first sample, gone on the second
        }
        #expect(!alive, "a process seen once then gone must count as an early exit, not a transient blip")
        #expect(await calls.count == 2)
    }

    @Test func theCheckIsStructurallyBoundedNotJustByCount() async {
        let checker = instantChecker(sampleCount: 1)
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let calls = Calls()
        let alive = await checker.staysAlive {
            _ = await calls.next()
            return true
        }
        #expect(alive)
        #expect(await calls.count == 1)
    }
}
