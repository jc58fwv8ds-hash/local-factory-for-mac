import Foundation

/// How a single attempt's failure should affect retrying (2026-12-27, widened for the signing/build step after
/// eval/realistic21-20261227): classifies the failure, not the device, since the same device can produce a
/// persistent reason (locked) on one attempt and a transient one (a dropped devicectl connection) on the next.
/// Project-configuration errors (missing scheme, unreadable settings) are rejected earlier in
/// `LocalPhysicalDeviceService.run` and never reach here -- only install, launch and the signed build step do.
public enum PhysicalDeviceRetryClassification: Sendable, Equatable {
    /// Worth retrying: the reason is unknown or looks like a one-off communication hiccup, not a cause that
    /// retrying the identical command would reproduce forever.
    case retryable
    /// Not worth retrying automatically: a standing condition (locked screen) or a real defect in the built app
    /// itself (it quit immediately at launch) that retrying the identical command cannot fix.
    case stopEarly
}

public enum PhysicalDeviceFailureClassifier {
    /// Reads the same reason strings `LocalPhysicalDeviceService` already writes for `installFailed`/
    /// `launchFailed` (see PhysicalDeviceServiceError.swift), instead of inventing a second vocabulary that could
    /// drift from the one place those strings are produced.
    public static func classify(_ error: PhysicalDeviceServiceError) -> PhysicalDeviceRetryClassification {
        switch error {
        case .launchFailed(let reason):
            guard let reason else { return .retryable }
            if reason.contains("ロック") { return .stopEarly }
            if reason.contains("起動してすぐに終了") { return .stopEarly }
            return .retryable
        case .installFailed:
            return .retryable
        case .buildFailed(let reason, _):
            // provisioningFailed/destinationUnavailable: a profile-propagation delay or a transient device
            // communication hiccup are both plausible, and retrying the identical build is cheap and bounded.
            // Every other reason's own `guidance` text already says a human action or a real code fix is
            // needed (sign into Xcode, pick a team, create a certificate, unlock the screen, fix the compile
            // error) -- retrying the identical command cannot do any of that.
            switch reason {
            case .provisioningFailed, .destinationUnavailable: return .retryable
            default: return .stopEarly
            }
        default:
            return .stopEarly
        }
    }

    /// Diagnostic-only (2026-12-27, widened 2026-12-28 twice): never affects the retry decision above, only
    /// the label attached to a final giving-up error. Looks for commonly-known Apple provisioning-quota
    /// wording in the raw build log -- this has never been confirmed against a real log from this project
    /// (none was captured before the 2026-12-27 fix), so a non-match says nothing either way; it is not a
    /// second classification path.
    ///
    /// First widening (2026-12-28, morning): added "an App-ID mention AND a quota-type word
    /// (maximum/too many)" as a category, alongside the original "app id limit"/"application id limit" fixed
    /// phrase, after finding a publicly reported wording ("You have registered too many App IDs...") that the
    /// original two fixed phrases would miss.
    ///
    /// Second widening (2026-12-28, evening, 監督 instruction to verify against Apple's own documentation
    /// where possible): re-checked every wording variant against primary/semi-primary sources via WebFetch
    /// (eval/realistic21-20261227/WEEKLY-APP-ID-LIMIT-PRIMARY-SOURCE-CHECK-20261228.md has the full source
    /// list and access dates). Found "Your maximum App ID limit has been reached" independently confirmed by
    /// several sources and already matched by the existing "app id limit" phrase -- no gap there. But also
    /// found a wording this function still missed: "You may only register 10 App IDs every 7 days" (cited as
    /// Apple's own API error 3013 by docs.sidestore.io/docs/troubleshooting/error-codes, accessed 2026-12-28)
    /// and "You cannot register more than 10 App IDs within a 7 day period" (a client tool's own wrapper
    /// wording for the same condition) -- neither says "maximum", "too many", or "limit" at all. Added a third
    /// category ("register" + "7 day" mentioned together) rather than two more fixed phrases, so a future
    /// variant using either wording keeps matching without a fourth hardcoded string.
    public static func accountLimitLikely(rawLog: String) -> Bool {
        let lowered = rawLog.lowercased()
        let mentionsAppID = lowered.contains("app id") || lowered.contains("application id")
        // Deliberately not a bare "limit" check on its own: a long xcodebuild log can mention an unrelated
        // network "rate limit" with no connection to the App-ID quota. "app id limit" as one contiguous phrase
        // is specific enough to keep as its own fixed case (the original 2026-12-27 phrasing).
        let mentionsQuotaWording = lowered.contains("maximum number of") || lowered.contains("too many")
        let mentionsRegistrationWindow = lowered.contains("register") && lowered.contains("7 day")
        return (mentionsAppID && (mentionsQuotaWording || mentionsRegistrationWindow))
            || lowered.contains("app id limit") || lowered.contains("application id limit")
    }
}

/// One attempt's outcome, kept as evidence regardless of what happens afterward (2026-12-27): a final failure
/// must be able to show its own working -- every reason tried, how it was classified, and whether the device
/// looked reachable again right before the next attempt -- not just a bare final error.
public struct PhysicalDeviceAttemptRecord: Sendable, Equatable {
    public let attempt: Int
    public let errorDescription: String
    public let classification: PhysicalDeviceRetryClassification
    /// Result of re-detecting the device (and re-checking its readiness) right before the next attempt; nil when
    /// no further attempt followed (stopped early, or this was the last attempt in the budget).
    public let deviceReachableBeforeRetry: Bool?

    public init(attempt: Int, errorDescription: String, classification: PhysicalDeviceRetryClassification,
                deviceReachableBeforeRetry: Bool?) {
        self.attempt = attempt
        self.errorDescription = errorDescription
        self.classification = classification
        self.deviceReachableBeforeRetry = deviceReachableBeforeRetry
    }
}

public enum PhysicalDeviceInstallLaunchOutcome: Sendable {
    case success(attempts: Int)
    /// All attempts within the bound are exhausted, or a `.stopEarly` cause ended things sooner; either way the
    /// full history is attached so the real reason for stopping is visible instead of a bare final error.
    case gaveUp(finalError: PhysicalDeviceServiceError, history: [PhysicalDeviceAttemptRecord])
}

/// Bounded retry around a single install+launch attempt (2026-12-27): classifies each failure, stops immediately
/// on a standing/non-retryable cause instead of burning the budget on a cause retrying can't fix, otherwise waits
/// a bounded backoff, re-detects the device before trying again, and never loops unboundedly -- `maxAttempts` is
/// a plain `for` loop bound, not a recursive or ever-growing retry. Success is reported only when the `attempt`
/// closure itself reports no error; nothing here silently treats a failed attempt as success.
public struct PhysicalDeviceInstallLaunchRetrier: Sendable {
    public let maxAttempts: Int
    private let backoff: @Sendable (Int) -> Duration
    private let sleep: @Sendable (Duration) async -> Void

    public init(
        maxAttempts: Int = 3,
        backoff: @escaping @Sendable (Int) -> Duration = { attempt in .seconds(min(3 * attempt, 15)) },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.backoff = backoff
        self.sleep = sleep
    }

    /// `attempt` performs one full install+launch try and returns the error it hit, or nil on success.
    /// `reDetectReachable` re-lists the device and re-checks its readiness; called only between attempts
    /// (never after the attempt that will be reported), and its result is recorded as evidence, not used to
    /// cut the run short early -- a stale unreachable reading should not forfeit the remaining budget when the
    /// device may reconnect within the backoff window.
    public func run(
        attempt: @Sendable (_ attemptNumber: Int) async -> PhysicalDeviceServiceError?,
        reDetectReachable: @Sendable (_ attemptNumber: Int) async -> Bool
    ) async -> PhysicalDeviceInstallLaunchOutcome {
        var history: [PhysicalDeviceAttemptRecord] = []
        for attemptNumber in 1...maxAttempts {
            guard let error = await attempt(attemptNumber) else {
                return .success(attempts: attemptNumber)
            }
            let classification = PhysicalDeviceFailureClassifier.classify(error)
            let description = error.errorDescription ?? String(describing: error)
            let isLastAttempt = attemptNumber == maxAttempts
            if classification == .stopEarly || isLastAttempt {
                history.append(PhysicalDeviceAttemptRecord(
                    attempt: attemptNumber, errorDescription: description, classification: classification,
                    deviceReachableBeforeRetry: nil))
                return .gaveUp(finalError: error, history: history)
            }
            await sleep(backoff(attemptNumber))
            let reachable = await reDetectReachable(attemptNumber)
            history.append(PhysicalDeviceAttemptRecord(
                attempt: attemptNumber, errorDescription: description, classification: classification,
                deviceReachableBeforeRetry: reachable))
        }
        // maxAttempts >= 1 guarantees the loop above always returns (success, stopEarly, or the final-attempt
        // branch), so this is unreachable; kept only because the compiler cannot see that invariant.
        return .gaveUp(finalError: .timedOut, history: history)
    }

    /// Folds the attempt history into the final error's own `reason` string, so a caller that just reads
    /// `error.errorDescription` (as `summary.json` does) still sees every attempt's reason and classification,
    /// not only the last one -- this is the one piece of evidence that must survive all the way to the record a
    /// task's own report reads, not just an in-memory log.
    public static func enrichedDescription(finalError: PhysicalDeviceServiceError,
                                            history: [PhysicalDeviceAttemptRecord], maxAttempts: Int) -> String {
        let trail = history.map { record -> String in
            let reachability = record.deviceReachableBeforeRetry.map { $0 ? "再検出: 到達可" : "再検出: 到達不可" }
            return "試行\(record.attempt)/\(maxAttempts)[\(record.classification == .stopEarly ? "恒常的" : "一過性候補")]: "
                + record.errorDescription + (reachability.map { "(\($0))" } ?? "")
        }.joined(separator: " / ")
        return trail
    }
}
