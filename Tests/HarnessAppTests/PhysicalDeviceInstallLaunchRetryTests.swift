import Foundation
import HarnessCore
import Testing

/// Covers the three required scenarios (2026-12-27, eval/coverage-audit-20261227/DEVICE-SELF-REPAIR-DESIGN-20261227.md):
/// a transient failure that recovers, a standing failure that stops early instead of wasting the retry budget,
/// and an unknown-reason failure that goes through the generic retryable path. No real device is used -- the
/// `attempt`/`reDetectReachable` closures are plain fakes.
struct PhysicalDeviceInstallLaunchRetryTests {
    private func instantRetrier(maxAttempts: Int = 3) -> PhysicalDeviceInstallLaunchRetrier {
        PhysicalDeviceInstallLaunchRetrier(maxAttempts: maxAttempts, backoff: { _ in .zero }, sleep: { _ in })
    }

    @Test func classifiesKnownStandingReasonsAsStopEarly() {
        #expect(PhysicalDeviceFailureClassifier.classify(.launchFailed("iPhone がロックされています。")) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.launchFailed("アプリが起動してすぐに終了しました(起動時の不具合)。")) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.launchFailed(nil)) == .retryable)
        #expect(PhysicalDeviceFailureClassifier.classify(.installFailed(nil)) == .retryable)
        #expect(PhysicalDeviceFailureClassifier.classify(.installFailed("devicectlでunavailableです")) == .retryable)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.generic)) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.provisioningFailed)) == .retryable)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.destinationUnavailable)) == .retryable)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.accountMissing)) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.teamMissing)) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.certificateMissing)) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.deviceLocked)) == .stopEarly)
        #expect(PhysicalDeviceFailureClassifier.classify(.buildFailed(.codeError)) == .stopEarly)
    }

    @Test func accountLimitLikelyIsDiagnosticOnlyAndRequiresBothWords() {
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "error: You have reached the maximum number of App IDs that can be created."))
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(rawLog: "App ID limit reached for this team."))
        #expect(!PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "error: No profile found matching the bundle identifier."))
        #expect(!PhysicalDeviceFailureClassifier.accountLimitLikely(rawLog: "maximum number of retries"))
    }

    /// 2026-12-28, eval/realistic21-20261227 (署名層の証拠固め): realistic21's 4 real
    /// `buildFailed(provisioningFailed)` failures left no captured raw log (the capture fix postdates them),
    /// so there is no confirmed real-log text to test against. These fixtures use a wording pattern for the
    /// free-account weekly App-ID quota (not a log this project has actually captured) specifically to pin
    /// that a second, differently worded variant is not missed, and that genuinely different provisioning
    /// failures are never misclassified as account-limit-likely.
    ///
    /// Honest provenance note (2026-12-28 evening, re-checked against primary/semi-primary sources -- see
    /// eval/realistic21-20261227/WEEKLY-APP-ID-LIMIT-PRIMARY-SOURCE-CHECK-20261228.md): this exact
    /// "registered too many App IDs" phrasing could NOT be independently re-confirmed today against any
    /// source found via web search -- every source found instead consistently reports "Your maximum App ID
    /// limit has been reached" (already covered by the "app id limit" fixed phrase, see the test below) or
    /// "You may only register 10 App IDs every 7 days" (covered by the new test below). This fixture is kept
    /// as a plausible-but-unconfirmed wording check, not represented as a confirmed real Apple string.
    @Test func accountLimitLikelyCatchesAnUnconfirmedButPlausibleWordingVariantTheOriginalTwoPhrasesWouldHaveMissed() {
        // "registered too many" never says "maximum" or "limit" at all -- the pre-2026-12-28 matcher
        // (maximum-number-of-app-id OR app-id-limit OR application-id-limit) would have missed this entirely.
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "error: You have registered too many App IDs in the last 7 days. Try again later."))
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "Too many Application IDs registered this week."))
    }

    /// 2026-12-28 evening: unlike the fixture above, this wording IS independently confirmed today --
    /// docs.sidestore.io/docs/troubleshooting/error-codes (accessed 2026-12-28) attributes "You may only
    /// register 10 App IDs every 7 days." to Apple's own developer-API error 3013 (distinguished there from
    /// SideStore's own client-side wrapper error 1009, "You cannot register more than 10 App IDs within a 7
    /// day period", also tested here since both are now real, found wordings). Neither says "maximum", "too
    /// many", or "limit" -- the pre-this-fix matcher would have missed both.
    @Test func accountLimitLikelyCatchesTheRegistrationWindowWordingConfirmedViaSideStoresDocumentedAppleErrorCode() {
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "error: You may only register 10 App IDs every 7 days."))
        #expect(PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "error: You cannot register more than 10 App IDs within a 7 day period."))
    }

    @Test func accountLimitLikelyNeverMisclassifiesADifferentRealProvisioningFailureAsTheAccountLimit() {
        // Typical wording for every OTHER PhysicalDeviceBuildFailure reason's own error path -- none of these
        // are the account-limit case, and none should ever be tagged as such.
        let otherFailureTexts = [
            "error: No Account for Team \"Taro Yamada\". Add a new account in Accounts settings.",
            "error: Signing for \"App\" requires a development team.",
            "error: No signing certificate \"iOS Development\" found.",
            "error: iPhone is locked. To use with Xcode, unlock iPhone and choose to trust it.",
            "error: Unable to find a destination matching the provisioning profile.",
            "error: No profile found matching the bundle identifier \"local.harness.sample\".",
            "/path/to/File.swift:12:5: error: cannot find 'foo' in scope",
        ]
        for text in otherFailureTexts {
            #expect(!PhysicalDeviceFailureClassifier.accountLimitLikely(rawLog: text), "false positive on: \(text)")
        }
    }

    @Test func accountLimitLikelyDoesNotFirePurelyOnAnUnrelatedRateLimitMention() {
        // A long xcodebuild log can mention an unrelated network "rate limit" somewhere, and separately mention
        // "App ID" elsewhere (e.g. just stating the bundle's App ID while building) -- the two co-occurring
        // must not, by themselves, look like the App-ID quota.
        #expect(!PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "warning: API rate limit exceeded while fetching metadata.\nApp ID: local.harness.sample\nBuild succeeded with warnings."))
    }

    /// 2026-12-28 evening: the new "register" + "7 day" category (added alongside the mentionsAppID check)
    /// must still require an App-ID mention -- a device re-registering, or an unrelated retry-after-7-days
    /// note, must not by themselves look like the App-ID quota.
    @Test func accountLimitLikelyDoesNotFirePurelyOnAnUnrelatedRegistrationOrSevenDayMention() {
        #expect(!PhysicalDeviceFailureClassifier.accountLimitLikely(
            rawLog: "Device registered successfully. If the build still fails, retry again in 7 days."))
    }

    @Test func aRetryableBuildFailureStopsEarlyOnceAKnownHumanActionIsNeeded() async {
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let attemptCalls = Calls()
        let retrier = PhysicalDeviceInstallLaunchRetrier(maxAttempts: 3, backoff: { _ in .zero }, sleep: { _ in })
        let outcome = await retrier.run(
            attempt: { attemptNumber in
                _ = await attemptCalls.next()
                // Looks retryable at first (provisioning), then reveals the real, non-retryable cause.
                return attemptNumber == 1 ? .buildFailed(.provisioningFailed) : .buildFailed(.accountMissing)
            },
            reDetectReachable: { _ in true }
        )
        #expect(await attemptCalls.count == 2, "stops as soon as a stopEarly reason is seen, not at the budget limit")
        guard case .gaveUp(_, let history) = outcome else { Issue.record("expected gaveUp"); return }
        #expect(history.map(\.classification) == [.retryable, .stopEarly])
    }

    @Test func aTransientFailureRecoversOnRetry() async {
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let calls = Calls()
        let redetects = Calls()
        let outcome = await instantRetrier().run(
            attempt: { _ in
                await calls.next() == 1 ? PhysicalDeviceServiceError.installFailed(nil) : nil
            },
            reDetectReachable: { _ in _ = await redetects.next(); return true }
        )
        guard case .success(let attempts) = outcome else {
            Issue.record("expected success, got \(outcome)"); return
        }
        #expect(attempts == 2)
        #expect(await redetects.count == 1, "re-detect must run exactly once, before the one retry")
    }

    @Test func aStandingFailureStopsEarlyWithoutExhaustingTheBudget() async {
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let attemptCalls = Calls()
        let redetectCalls = Calls()
        let outcome = await instantRetrier(maxAttempts: 5).run(
            attempt: { _ in _ = await attemptCalls.next(); return .launchFailed("iPhone がロックされています。") },
            reDetectReachable: { _ in _ = await redetectCalls.next(); return true }
        )
        guard case .gaveUp(let finalError, let history) = outcome else {
            Issue.record("expected gaveUp, got \(outcome)"); return
        }
        #expect(await attemptCalls.count == 1, "a standing cause must stop after the first attempt, not use all 5")
        #expect(await redetectCalls.count == 0, "no retry follows a stopEarly failure, so no re-detect should run")
        #expect(history.count == 1)
        #expect(history[0].classification == .stopEarly)
        if case .launchFailed = finalError {} else { Issue.record("expected launchFailed, got \(finalError)") }
    }

    @Test func anUnknownReasonFailureExhaustsTheGenericRetryPathHonestly() async {
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let attemptCalls = Calls()
        let redetectCalls = Calls()
        let outcome = await instantRetrier(maxAttempts: 3).run(
            attempt: { _ in _ = await attemptCalls.next(); return .installFailed(nil) },
            reDetectReachable: { _ in await redetectCalls.next() % 2 == 1 } // alternates true/false, as evidence only
        )
        guard case .gaveUp(let finalError, let history) = outcome else {
            Issue.record("expected gaveUp, got \(outcome)"); return
        }
        #expect(await attemptCalls.count == 3, "an unknown reason must use the full retry budget, not stop early")
        #expect(await redetectCalls.count == 2, "re-detect runs between attempts only: 2 times for 3 attempts")
        #expect(history.count == 3)
        #expect(history.allSatisfy { $0.classification == .retryable })
        #expect(history[0].deviceReachableBeforeRetry == true)
        #expect(history[1].deviceReachableBeforeRetry == false)
        #expect(history[2].deviceReachableBeforeRetry == nil, "the final attempt has no retry after it, so no re-detect result")
        if case .installFailed = finalError {} else { Issue.record("expected installFailed, got \(finalError)") }
    }

    @Test func theRetryIsStructurallyBoundedNotJustByCount() async {
        // maxAttempts: 1 means a single try, never a retry, regardless of classification.
        actor Calls { var count = 0; func next() -> Int { count += 1; return count } }
        let attemptCalls = Calls()
        let outcome = await instantRetrier(maxAttempts: 1).run(
            attempt: { _ in _ = await attemptCalls.next(); return .installFailed(nil) },
            reDetectReachable: { _ in true }
        )
        #expect(await attemptCalls.count == 1)
        guard case .gaveUp(_, let history) = outcome else { Issue.record("expected gaveUp"); return }
        #expect(history.count == 1)
    }

    @Test func enrichedDescriptionCarriesEveryAttemptsReasonAndClassification() {
        let history = [
            PhysicalDeviceAttemptRecord(attempt: 1, errorDescription: "最初の理由", classification: .retryable,
                                        deviceReachableBeforeRetry: true),
            PhysicalDeviceAttemptRecord(attempt: 2, errorDescription: "二回目の理由", classification: .retryable,
                                        deviceReachableBeforeRetry: nil)
        ]
        let text = PhysicalDeviceInstallLaunchRetrier.enrichedDescription(
            finalError: .installFailed("二回目の理由"), history: history, maxAttempts: 2)
        #expect(text.contains("最初の理由"))
        #expect(text.contains("二回目の理由"))
        #expect(text.contains("試行1/2"))
        #expect(text.contains("試行2/2"))
    }
}
