import HarnessCore
import Observation

enum AppleAppLibraryPhase: Equatable {
    case idle
    case loading
    case installing
}

@MainActor
@Observable
final class AppleAppLibrarySession {
    var apps: [InstallableAppleApp] = []
    var devices: [PhysicalAppleDevice] = []
    var selectedAppID: String?
    var selectedPlatforms = Set<AppleAppPlatform>()
    var selectedDeviceIDs: [AppleAppPlatform: String] = [:]
    var phase: AppleAppLibraryPhase = .idle
    var activePlatform: AppleAppPlatform?
    var installStage: AppleAppInstallStage?
    var reports: [AppleAppInstallReport] = []
    /// The Watch side did not arrive while the iPhone side did: why, for the split result (2026-12-16).
    var watchProblem: String?
    var errorMessage: String?
    var statusMessage: String?

    @ObservationIgnored private let provider: any AppleAppLibraryProviding
    @ObservationIgnored private var sources: [AppleAppSource]
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Where installs to a device are recorded with their signature's expiry (tests use their own file).
    @ObservationIgnored var installRecordStore = DeviceInstallRecordStore.standard

    init(sources: [AppleAppSource], provider: any AppleAppLibraryProviding) {
        self.sources = sources
        self.provider = provider
    }

    var selectedApp: InstallableAppleApp? {
        apps.first { $0.id == selectedAppID }
    }

    var isBusy: Bool { phase != .idle }

    var installationOrder: [AppleAppPlatform] {
        guard let selectedApp else { return [] }
        return AppleAppInstallSelectionPolicy.installationOrder(
            requested: selectedPlatforms,
            app: selectedApp
        )
    }

    var canInstall: Bool {
        guard !isBusy, !installationOrder.isEmpty, let selectedApp else { return false }
        // No team condition (2026-12-16): a project whose team was never set is set up by the install itself.
        return installationOrder.allSatisfy { platform in
            selectedDevice(for: platform) != nil
                && selectedDevice(for: platform)?.reachability != .unavailable
                && selectedApp.configuration(for: platform)?.signingStyle == .automatic
                && selectedApp.configuration(for: platform)?.hasUsableBundleIdentifier == true
        }
    }

    /// Why an install cannot start, in the order the user can act on it; nil when it can.
    var installBlockReason: String? {
        guard let selectedApp, !installationOrder.isEmpty else {
            return "インストールする端末を選択してください。"
        }
        for platform in installationOrder {
            guard let configuration = selectedApp.configuration(for: platform) else { continue }
            if selectedDevice(for: platform) == nil {
                return "\(platform.displayName)が見つかりません。ケーブルか同じ Wi-Fi でつないでください。"
            }
            if let device = selectedDevice(for: platform), device.reachability == .unavailable {
                return "\(platform.displayName)(\(device.name))はdevicectlでunavailableです"
                    + (device.reachabilityDetail.map { "(\($0))" } ?? "")
                    + "。iPhoneのBluetoothを一時的に切るか、iPhoneを離してWatchがWi-Fiにつながるようにしてください。"
            }
            if configuration.signingStyle != .automatic {
                return "Automatically manage signingが無効です。XcodeのSigning & Capabilitiesで有効にしてください。"
            }
            if !configuration.hasUsableBundleIdentifier {
                return "Bundle Identifierが未設定です。Xcodeで固有のBundle Identifierを設定してください。"
            }
        }
        return nil
    }

    func updateSources(_ newSources: [AppleAppSource]) {
        sources = newSources
    }

    func refresh() {
        guard !isBusy else { return }
        phase = .loading
        errorMessage = nil
        statusMessage = nil
        reports = []
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let discovered = try await provider.discoverApps(in: sources)
                try Task.checkCancellation()
                let connected = (try? await provider.listDevices()) ?? []
                try Task.checkCancellation()
                apps = Self.oneTilePerApp(discovered)
                devices = connected
                normalizeDeviceSelection()
                if !discovered.contains(where: { $0.id == selectedAppID }) {
                    selectedAppID = discovered.first?.id
                }
                selectDefaultPlatforms()
                statusMessage = "アプリと接続端末を更新しました"
            } catch is CancellationError {
                errorMessage = "更新を停止しました。"
            } catch {
                errorMessage = error.localizedDescription
            }
            phase = .idle
            task = nil
        }
    }

    /// One tile for one app (2026-11-04: a project's two schemes and an older copy of a project each made their own tile,
    /// four tiles for two apps). The same bundle identifiers mean the same app; the first found stays, and the bundled
    /// Remote comes first in the sources.
    nonisolated static func oneTilePerApp(_ found: [InstallableAppleApp]) -> [InstallableAppleApp] {
        var seen = Set<String>()
        return found.filter { app in
            let main = app.configuration(for: .iPhone)?.bundleIdentifier ?? app.configuration(for: .appleWatch)?.bundleIdentifier ?? app.id
            return seen.insert(main).inserted
        }
    }

    func selectApp(_ id: String) {
        guard !isBusy, apps.contains(where: { $0.id == id }) else { return }
        selectedAppID = id
        reports = []
        errorMessage = nil
        selectDefaultPlatforms()
    }

    func toggle(_ platform: AppleAppPlatform) {
        guard !isBusy, let app = selectedApp,
              app.configuration(for: platform) != nil else { return }
        if selectedPlatforms.contains(platform) {
            selectedPlatforms.remove(platform)
            if platform == .iPhone,
               selectedPlatforms.contains(.appleWatch),
               app.configuration(for: .appleWatch)?.watchRelationship == .requiresCompanion {
                selectedPlatforms.remove(.appleWatch)
            }
        } else {
            selectedPlatforms.insert(platform)
        }
        selectedPlatforms = Set(
            AppleAppInstallSelectionPolicy.installationOrder(
                requested: selectedPlatforms,
                app: app
            )
        )
    }

    func selectDevice(_ id: String, for platform: AppleAppPlatform) {
        guard devices.contains(where: { $0.id == id && $0.platform == platform }) else { return }
        selectedDeviceIDs[platform] = id
    }

    func devices(for platform: AppleAppPlatform) -> [PhysicalAppleDevice] {
        devices.filter { $0.platform == platform }
    }

    func selectedDevice(for platform: AppleAppPlatform) -> PhysicalAppleDevice? {
        let id = selectedDeviceIDs[platform]
        return devices.first { $0.id == id && $0.platform == platform }
    }

    /// One press (2026-11-04, the user: installing needs one button): every device this app runs on that is here now.
    /// A device that is not here is left out and named afterwards; nothing else is asked.
    func installOnEveryDevice(_ appID: String) {
        guard !isBusy else { return }
        selectApp(appID)
        guard let app = selectedApp else { return }
        // An unavailable Watch is not ready: the iPhone side still installs, and the Watch side is reported
        // as not arrived instead of being silently dropped or futilely retried (2026-12-16).
        let ready = app.supportedPlatforms.filter {
            devices(for: $0).contains { $0.reachability != .unavailable }
        }
        selectedPlatforms = Set(AppleAppInstallSelectionPolicy.installationOrder(requested: Set(ready), app: app))
        for platform in selectedPlatforms
        where selectedDevice(for: platform) == nil || selectedDevice(for: platform)?.reachability == .unavailable {
            selectedDeviceIDs[platform] = devices(for: platform).first { $0.reachability != .unavailable }?.id
        }
        guard canInstall else {
            errorMessage = ready.isEmpty
                ? (WatchInstallReachability.problem(
                    hasWatchCompanion: app.configuration(for: .appleWatch) != nil, devices: devices)
                    ?? "端末が見つかりません。ケーブルか同じ Wi-Fi でつないでください。")
                : installBlockReason ?? "インストールを開始できませんでした。"
            return
        }
        installSelected()
    }

    func installSelected() {
        guard canInstall, let app = selectedApp else { return }
        phase = .installing
        reports = []
        watchProblem = nil
        errorMessage = nil
        statusMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                for platform in installationOrder {
                    guard let device = selectedDevice(for: platform) else {
                        throw AppleAppLibraryError.incompatibleDevice
                    }
                    activePlatform = platform
                    do {
                        let report = try await provider.install(app, on: device) { [weak self] stage in
                            await self?.setStage(stage, platform: platform)
                        }
                        reports.append(report)
                        if report.profile != nil {
                            installRecordStore.record(DeviceInstallRecord(
                                appKey: app.source.rootPath, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                deviceName: report.deviceName, profile: report.profile))
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // The iPhone side is in; a Watch failure is a split result, not a plain failure
                        // and never a plain success (2026-12-16).
                        guard platform == .appleWatch,
                              reports.contains(where: { $0.platform == .iPhone }) else { throw error }
                        watchProblem = error.localizedDescription
                    }
                }
                if watchProblem == nil {
                    watchProblem = reports.compactMap(\.watchProblem).first
                        ?? WatchInstallReachability.problem(
                            hasWatchCompanion: app.configuration(for: .appleWatch) != nil
                                && !reports.contains { $0.platform == .appleWatch },
                            devices: devices)
                }
                statusMessage = completionMessage(app: app)
                errorMessage = reports.compactMap(\.launchProblem).first ?? watchProblem
            } catch is CancellationError {
                errorMessage = "インストールを停止しました。"
            } catch {
                errorMessage = error.localizedDescription
            }
            phase = .idle
            activePlatform = nil
            installStage = nil
            task = nil
        }
    }

    /// 入れ直す (2026-10-12, the user's request): the app of the record installed again on the same device, one press.
    /// Returns why it cannot start (the app or the device is not here), or nil once the install has begun.
    @discardableResult
    func reinstall(_ record: DeviceInstallRecord) -> String? {
        guard !isBusy else { return "ほかのインストールが終わってから押してください。" }
        guard let app = apps.first(where: { $0.source.rootPath == record.appKey }) else {
            return "「\(record.appName)」のプロジェクトが見つかりません。作成アプリの一覧を更新してください。"
        }
        guard let device = devices.first(where: { $0.deviceIdentifier == record.deviceIdentifier }) else {
            return "\(record.deviceName) が見つかりません。ケーブルか同じ Wi-Fi でつないでから、もう一度押してください。"
        }
        selectApp(app.id)
        phase = .installing
        reports = []
        watchProblem = nil
        errorMessage = nil
        statusMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                activePlatform = device.platform
                let report = try await provider.install(app, on: device) { [weak self] stage in
                    await self?.setStage(stage, platform: device.platform)
                }
                reports.append(report)
                let renewed = DeviceInstallRecord(appKey: record.appKey, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                                  deviceName: report.deviceName, profile: report.profile)
                if report.profile != nil { installRecordStore.record(renewed) }
                watchProblem = report.watchProblem
                statusMessage = WatchInstallReachability.splitMessage(
                    phoneDone: "\(app.displayName)を\(device.name)に入れ直しました"
                        + (renewed.expiryNote().map { "(\($0))" } ?? ""),
                    watchProblem: report.watchProblem)
                errorMessage = report.launchProblem ?? report.watchProblem
            } catch is CancellationError {
                errorMessage = "インストールを停止しました。"
            } catch {
                errorMessage = error.localizedDescription
            }
            phase = .idle
            activePlatform = nil
            installStage = nil
            task = nil
        }
        return nil
    }

    func stop() {
        task?.cancel()
    }

    func present(error: Error) {
        errorMessage = error.localizedDescription
        statusMessage = nil
    }

    private func selectDefaultPlatforms() {
        guard let app = selectedApp else {
            selectedPlatforms = []
            return
        }
        if app.configuration(for: .iPhone) != nil {
            selectedPlatforms = [.iPhone]
        } else if app.configuration(for: .appleWatch) != nil {
            selectedPlatforms = [.appleWatch]
        } else {
            selectedPlatforms = []
        }
        selectedPlatforms = Set(
            AppleAppInstallSelectionPolicy.installationOrder(
                requested: selectedPlatforms,
                app: app
            )
        )
    }

    private func normalizeDeviceSelection() {
        for platform in AppleAppPlatform.allCases {
            let available = devices(for: platform)
            if !available.contains(where: { $0.id == selectedDeviceIDs[platform] }) {
                selectedDeviceIDs[platform] = available.first?.id
            }
        }
    }

    private func setStage(_ stage: AppleAppInstallStage, platform: AppleAppPlatform) {
        activePlatform = platform
        installStage = stage
    }

    private func completionMessage(app: InstallableAppleApp) -> String {
        let targets = reports.map { $0.platform.displayName }.joined(separator: "と")
        // Installed but not opened (an untrusted developer on the iPhone): do not claim it was launched.
        let opened = reports.allSatisfy { $0.launchProblem == nil }
        let done = "\(app.displayName)を\(targets)" + (opened ? "で起動しました" : "に入れました")
        // iPhone in, Watch not arrived: say exactly that (2026-12-16).
        return WatchInstallReachability.splitMessage(phoneDone: done, watchProblem: watchProblem)
    }
}
