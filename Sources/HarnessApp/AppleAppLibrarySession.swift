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

    @ObservationIgnored let provider: any AppleAppLibraryProviding
    @ObservationIgnored private var sources: [AppleAppSource]
    @ObservationIgnored var task: Task<Void, Never>?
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
}
