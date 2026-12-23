import Foundation
import HarnessCore

/// Free-account signatures renewed without being asked (2026-11-11, the user: 「無料署名とかの設定もアプリが自動で行う
/// ようにしてほしい」). While the app is open, an app it installed whose profile runs out within a day is installed again on
/// the same device when that device is connected; the install renews the profile (ProvisioningProfileRenewal) and the new
/// date is told. A device that is not connected is tried again later.
///
/// Failures are not swallowed (2026-12-16): the same failure three times in a row stops automatic attempts for that
/// app and device (the repair budget), and the stopping failure is told. An icon-less app therefore cannot be
/// reinstalled on a loop, and a Watch companion that did not arrive is reported split from the iPhone result.
extension WorkspaceStore {
    func renewExpiringSignatures(records: DeviceInstallRecordStore = .standard,
                                 limiter: AutomaticInstallAttemptLimiter = .shared, now: Date = .now) async {
        let due = records.load().filter { $0.needsReinstall(now: now) }
        guard !due.isEmpty, !SigningRenewalState.shared.isRunning else { return }
        SigningRenewalState.shared.isRunning = true
        defer { SigningRenewalState.shared.isRunning = false }
        let provider = appleAppLibraryProvider
        guard let apps = try? await provider.discoverApps(in: appleAppSources),
              let devices = try? await provider.listDevices() else { return }
        var renewed: [String] = []
        var failures: [String] = []
        for record in due {
            guard let app = apps.first(where: { $0.source.rootPath == record.appKey }),
                  let device = devices.first(where: { $0.deviceIdentifier == record.deviceIdentifier }) else { continue }
            // Already stopped by the budget: do not attempt (or report) the same failure again.
            if SigningRenewalState.shared.isStopped(appKey: record.appKey, deviceIdentifier: record.deviceIdentifier) {
                continue
            }
            // Attempt ceiling (2026-12-17（木）): even succeeding renewals stop after the daily cap, so a
            // record that never updates cannot reinstall the same app every cycle forever.
            let attemptKey = InstallFailureBudget.keyPrefix(
                appKey: record.appKey, deviceIdentifier: record.deviceIdentifier)
            guard limiter.tryAcquire(key: attemptKey, now: now) else {
                if SigningRenewalState.shared.markRateLimitReported(
                    appKey: record.appKey, deviceIdentifier: record.deviceIdentifier) {
                    failures.append("\(record.appName)(\(record.deviceName)): 自動での入れ直しが1日の上限"
                        + "（\(AutomaticInstallAttemptLimiter.limit)回）に達したため止めました。")
                }
                continue
            }
            do {
                let report = try await provider.install(app, on: device, onStage: { _ in })
                SigningRenewalState.shared.recordSuccess(
                    appKey: record.appKey, deviceIdentifier: record.deviceIdentifier)
                let fresh = DeviceInstallRecord(appKey: record.appKey, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                                deviceName: report.deviceName, profile: report.profile)
                if report.profile != nil { _ = records.record(fresh) }
                let done = "\(report.appName)(\(report.deviceName)、" + (fresh.expiryNote() ?? "期限は不明") + ")"
                renewed.append(WatchInstallReachability.splitMessage(phoneDone: done, watchProblem: report.watchProblem))
            } catch {
                // An icon failure already counted by the installer's budget: repeats after it stopped stay quiet.
                if case let AppleAppLibraryError.iconMissing(_, _, alreadyStopped) = error, alreadyStopped {
                    SigningRenewalState.shared.markStopped(
                        appKey: record.appKey, deviceIdentifier: record.deviceIdentifier)
                    continue
                }
                // Keyed by the failure itself, not its wording: the icon error gains a "stopped" sentence
                // on the third occurrence, which must still count as the same failure.
                let failureKey: String
                if case let AppleAppLibraryError.iconMissing(problem, _, _) = error {
                    failureKey = problem.message
                } else {
                    failureKey = error.localizedDescription
                }
                let attempts = SigningRenewalState.shared.recordFailure(
                    appKey: record.appKey, deviceIdentifier: record.deviceIdentifier,
                    failure: failureKey)
                let alreadySaidStopped: Bool
                if case let AppleAppLibraryError.iconMissing(_, errorAttempts, _) = error {
                    alreadySaidStopped = errorAttempts >= InstallFailureBudget.limit
                } else { alreadySaidStopped = false }
                failures.append("\(record.appName)(\(record.deviceName)): \(error.localizedDescription)"
                    + (attempts >= InstallFailureBudget.limit && !alreadySaidStopped
                        ? "同じ失敗が\(InstallFailureBudget.limit)回続いたため、自動での入れ直しを止めました。" : ""))
            }
        }
        if !renewed.isEmpty {
            presentNotice("署名の期限が近いアプリを自動で入れ直しました: " + renewed.joined(separator: "、"), kind: .information)
        }
        if !failures.isEmpty {
            presentNotice("署名の自動更新ができませんでした: " + failures.joined(separator: "、"), kind: .error)
        }
    }
}

@MainActor
final class SigningRenewalState {
    static let shared = SigningRenewalState()
    var isRunning = false
    /// The same-failure budget for automatic renewals, keyed like the installer's.
    let budget = InstallFailureBudget()
    private var stopped: Set<String> = []
    private var rateLimitReported: Set<String> = []

    /// True the first time the attempt ceiling is reported for this app and device, so the hourly cycle
    /// does not repeat the same notice.
    func markRateLimitReported(appKey: String, deviceIdentifier: String) -> Bool {
        rateLimitReported.insert(prefix(appKey: appKey, deviceIdentifier: deviceIdentifier)).inserted
    }

    private func prefix(appKey: String, deviceIdentifier: String) -> String {
        InstallFailureBudget.keyPrefix(appKey: appKey, deviceIdentifier: deviceIdentifier)
    }

    func isStopped(appKey: String, deviceIdentifier: String) -> Bool {
        stopped.contains(prefix(appKey: appKey, deviceIdentifier: deviceIdentifier))
    }

    func markStopped(appKey: String, deviceIdentifier: String) {
        stopped.insert(prefix(appKey: appKey, deviceIdentifier: deviceIdentifier))
    }

    /// Records a renewal failure; reaching the limit stops further automatic attempts for that app and device.
    @discardableResult
    func recordFailure(appKey: String, deviceIdentifier: String, failure: String) -> Int {
        let key = InstallFailureBudget.key(appKey: appKey, deviceIdentifier: deviceIdentifier, failure: failure)
        let attempts = budget.recordFailure(key: key)
        if attempts >= InstallFailureBudget.limit { markStopped(appKey: appKey, deviceIdentifier: deviceIdentifier) }
        return attempts
    }

    func recordSuccess(appKey: String, deviceIdentifier: String) {
        budget.recordSuccess(keyPrefix: prefix(appKey: appKey, deviceIdentifier: deviceIdentifier))
        stopped.remove(prefix(appKey: appKey, deviceIdentifier: deviceIdentifier))
    }

    func reset() {
        budget.reset()
        stopped = []
        rateLimitReported = []
        isRunning = false
    }
}
