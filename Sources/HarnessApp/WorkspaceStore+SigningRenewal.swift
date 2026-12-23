import Foundation
import HarnessCore

/// Free-account signatures renewed without being asked (2026-11-11, the user: 「無料署名とかの設定もアプリが自動で行う
/// ようにしてほしい」). While the app is open, an app it installed whose profile runs out within a day is installed again on
/// the same device when that device is connected; the install renews the profile (ProvisioningProfileRenewal) and the new
/// date is told. A device that is not connected is tried again later.
///
/// Failures are not swallowed (2026-12-16): what stops automatic tries (AutomaticInstallLimiter) is told once, with the
/// button that installs by hand. An icon-less app therefore cannot be reinstalled on a loop, and a Watch companion that
/// did not arrive is reported split from the iPhone result.
extension WorkspaceStore {
    static let reinstallByHand = "「Apps」の画面で「入れ直す」を押せば入れられます。"

    /// Once at launch: the apps on a device whose signature runs out by tomorrow, and which of them wait for the person.
    func announceExpiringSignatures(now: Date = .now) {
        let due = installRecords.load().filter { $0.needsReinstall(now: now) }
        guard !due.isEmpty else { return }
        func list(_ records: [DeviceInstallRecord]) -> String {
            records.compactMap { record in record.expiryNote(now: now).map { "\(record.appName)(\($0))" } }.joined(separator: "、")
        }
        var stopped: [AutomaticInstallStop: [DeviceInstallRecord]] = [:]
        var going: [DeviceInstallRecord] = []
        for record in due {
            let work = AutomaticInstallWork.renewal(of: record)
            guard let stop = automaticInstalls.stop(of: work, now: now) else { going.append(record); continue }
            stopped[stop, default: []].append(record)
            _ = SigningRenewalState.shared.tells(stop, of: work)
        }
        var parts: [String] = []
        if !going.isEmpty {
            parts.append(list(going) + "。端末がつながっていれば自動で入れ直します(つながっていなければ、つないだあとに入れ直します)。")
        }
        parts += stopped.map { list($0.value) + "。" + $0.key.message + Self.reinstallByHand }.sorted()
        presentNotice(parts.joined(separator: "\n"), kind: .information)
    }

    func renewExpiringSignatures(now: Date = .now) async {
        let due = installRecords.load().filter { $0.needsReinstall(now: now) }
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
            let work = AutomaticInstallWork.renewal(of: record)
            if let stop = automaticInstalls.begin(work, now: now) {
                if SigningRenewalState.shared.tells(stop, of: work) {
                    failures.append("\(record.appName)(\(record.deviceName)): " + stop.message + Self.reinstallByHand)
                }
                continue
            }
            SigningRenewalState.shared.goesOn(work)
            do {
                let report = try await provider.install(app, on: device, onStage: { _ in })
                automaticInstalls.succeeded(work, now: now)
                let fresh = DeviceInstallRecord(appKey: record.appKey, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                                deviceName: report.deviceName, profile: report.profile)
                if report.profile != nil { installRecords.record(fresh) }
                let done = "\(report.appName)(\(report.deviceName)、" + (fresh.expiryNote() ?? "期限は不明") + ")"
                renewed.append(WatchInstallReachability.splitMessage(phoneDone: done, watchProblem: report.watchProblem))
            } catch {
                let stop = automaticInstalls.failed(work, Self.failureWords(error), now: now)
                let told = stop.map { SigningRenewalState.shared.tells($0, of: work) } ?? false
                // The installer's own icon count (tries by hand too) may have told its end before.
                if case let AppleAppLibraryError.iconMissing(_, _, alreadyStopped) = error, alreadyStopped, !told { continue }
                failures.append("\(record.appName)(\(record.deviceName)): \(error.localizedDescription)"
                    + (told ? (stop?.message ?? "") + Self.reinstallByHand : ""))
            }
        }
        if !renewed.isEmpty {
            presentNotice("署名の期限が近いアプリを自動で入れ直しました: " + renewed.joined(separator: "、"), kind: .information)
        }
        if !failures.isEmpty {
            presentNotice("署名の自動更新ができませんでした: " + failures.joined(separator: "\n"), kind: .error)
        }
    }

    /// The failure itself, not its wording: the icon error gains a sentence at the third time, and is still the same.
    static func failureWords(_ error: any Error) -> String {
        switch error {
        case AppleAppLibraryError.iconMissing(let problem, _, _), PhysicalDeviceServiceError.iconMissing(let problem, _, _): problem.message
        default: error.localizedDescription
        }
    }
}

@MainActor
final class SigningRenewalState {
    static let shared = SigningRenewalState()
    var isRunning = false
    /// What was told since the launch, so that the hourly cycle does not repeat it. What is stopped is not kept here.
    private var told: [AutomaticInstallWork: AutomaticInstallStop] = [:]

    /// True the first time this stop of this work is to be told.
    func tells(_ stop: AutomaticInstallStop, of work: AutomaticInstallWork) -> Bool {
        told.updateValue(stop, forKey: work) != stop
    }

    /// A try went ahead: a stop after it is told anew.
    func goesOn(_ work: AutomaticInstallWork) { told[work] = nil }

    func reset() {
        told = [:]
        isRunning = false
    }
}
