import Foundation

public enum PhysicalDeviceConnection: String, Equatable, Sendable {
    case wired
    case wireless
    case unknown

    public var displayName: String {
        switch self {
        case .wired: "USB接続"
        case .wireless: "ワイヤレス接続"
        case .unknown: "接続中"
        }
    }
}

/// Whether devicectl can reach the device for an install right now (2026-12-16: a Watch can sit in the list as
/// `unavailable` for weeks; installing only the iPhone side must not read as success).
public enum PhysicalDeviceReachability: String, Equatable, Sendable {
    case available
    case unavailable
    case unknown
}

public struct PhysicalAppleDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let platform: AppleAppPlatform
    public let name: String
    public let modelName: String
    public let osVersion: String
    public let connection: PhysicalDeviceConnection
    public let isPaired: Bool
    public let isDeveloperModeEnabled: Bool
    public let isBooted: Bool
    public let reachability: PhysicalDeviceReachability
    /// Bounded devicectl state for the report, e.g. "unavailable、最終接続 2026-11-27".
    public let reachabilityDetail: String?
    public let deviceIdentifier: String
    let destinationIdentifier: String

    public init(
        id: String,
        platform: AppleAppPlatform = .iPhone,
        name: String,
        modelName: String,
        osVersion: String,
        connection: PhysicalDeviceConnection,
        isPaired: Bool,
        isDeveloperModeEnabled: Bool,
        isBooted: Bool,
        reachability: PhysicalDeviceReachability = .unknown,
        reachabilityDetail: String? = nil
    ) {
        self.init(
            id: id,
            platform: platform,
            deviceIdentifier: id,
            destinationIdentifier: id,
            name: name,
            modelName: modelName,
            osVersion: osVersion,
            connection: connection,
            isPaired: isPaired,
            isDeveloperModeEnabled: isDeveloperModeEnabled,
            isBooted: isBooted,
            reachability: reachability,
            reachabilityDetail: reachabilityDetail
        )
    }

    init(
        id: String,
        platform: AppleAppPlatform,
        deviceIdentifier: String,
        destinationIdentifier: String,
        name: String,
        modelName: String,
        osVersion: String,
        connection: PhysicalDeviceConnection,
        isPaired: Bool,
        isDeveloperModeEnabled: Bool,
        isBooted: Bool,
        reachability: PhysicalDeviceReachability = .unknown,
        reachabilityDetail: String? = nil
    ) {
        self.id = id
        self.platform = platform
        self.deviceIdentifier = deviceIdentifier
        self.destinationIdentifier = destinationIdentifier
        self.name = name
        self.modelName = modelName
        self.osVersion = osVersion
        self.connection = connection
        self.isPaired = isPaired
        self.isDeveloperModeEnabled = isDeveloperModeEnabled
        self.isBooted = isBooted
        self.reachability = reachability
        self.reachabilityDetail = reachabilityDetail
    }
}

public enum XcodeSigningStyle: String, Equatable, Sendable {
    case automatic
    case manual
    case unknown
}

public struct PhysicalDeviceProjectConfiguration: Equatable, Sendable {
    public let containerName: String
    public let scheme: String
    public let productName: String
    public let bundleIdentifier: String?
    public let signingStyle: XcodeSigningStyle
    /// The DEVELOPMENT_TEAM value itself (validated); see AppleAppBuildConfiguration.developmentTeam.
    public let developmentTeam: String?
    /// The Xcode target this configuration came from, for selecting it in Xcode's signing editor.
    public let targetName: String?
    public var hasDevelopmentTeam: Bool { developmentTeam != nil }
    public let isIOSApplication: Bool
    let appIconName: String?
    let targetBuildDirectory: String?
    let fullProductName: String?

    public init(
        containerName: String,
        scheme: String,
        productName: String,
        bundleIdentifier: String?,
        signingStyle: XcodeSigningStyle,
        developmentTeam: String? = nil,
        targetName: String? = nil,
        isIOSApplication: Bool
    ) {
        self.init(
            containerName: containerName,
            scheme: scheme,
            productName: productName,
            bundleIdentifier: bundleIdentifier,
            signingStyle: signingStyle,
            developmentTeam: developmentTeam,
            targetName: targetName,
            isIOSApplication: isIOSApplication,
            appIconName: nil,
            targetBuildDirectory: nil,
            fullProductName: nil
        )
    }

    init(
        containerName: String,
        scheme: String,
        productName: String,
        bundleIdentifier: String?,
        signingStyle: XcodeSigningStyle,
        developmentTeam: String?,
        targetName: String?,
        isIOSApplication: Bool,
        appIconName: String? = nil,
        targetBuildDirectory: String?,
        fullProductName: String?
    ) {
        self.containerName = containerName
        self.scheme = scheme
        self.productName = productName
        self.bundleIdentifier = bundleIdentifier
        self.signingStyle = signingStyle
        self.developmentTeam = developmentTeam
        self.targetName = targetName
        self.isIOSApplication = isIOSApplication
        self.appIconName = appIconName
        self.targetBuildDirectory = targetBuildDirectory
        self.fullProductName = fullProductName
    }

    public var hasUsableBundleIdentifier: Bool {
        guard let bundleIdentifier else { return false }
        let value = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= 255,
              value.contains("."),
              !value.contains("$("),
              !value.lowercased().contains("your.bundle") else { return false }
        return value.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-")).contains($0)
        }
    }
}

public enum PhysicalDeviceSetupRequirement: String, CaseIterable, Equatable, Sendable {
    case verifyDeviceState
    case pairDevice
    case enableDeveloperMode
    case unlockDevice
    case selectAutomaticSigning
    case selectDevelopmentTeam
    case configureBundleIdentifier
    case selectIOSApplication

    public var title: String {
        switch self {
        case .verifyDeviceState: "端末の接続・開発準備状態の再確認"
        case .pairDevice: "Macとのペアリング"
        case .enableDeveloperMode: "Developer Mode"
        case .unlockDevice: "iPhoneの接続状態"
        case .selectAutomaticSigning: "自動署名"
        case .selectDevelopmentTeam: "Personal Team"
        case .configureBundleIdentifier: "Bundle Identifier"
        case .selectIOSApplication: "iOSアプリのscheme"
        }
    }
}

public struct PhysicalDeviceReadiness: Equatable, Sendable {
    public let device: PhysicalAppleDevice
    public let project: PhysicalDeviceProjectConfiguration
    public let requirements: [PhysicalDeviceSetupRequirement]
    public let preparation: DevicePreparationSnapshot?

    public init(
        device: PhysicalAppleDevice,
        project: PhysicalDeviceProjectConfiguration,
        requirements: [PhysicalDeviceSetupRequirement],
        preparation: DevicePreparationSnapshot? = nil
    ) {
        self.device = device
        self.project = project
        self.requirements = requirements
        self.preparation = preparation
    }

    public var canRun: Bool {
        requirements.isEmpty && preparation?.isReady(for: device.deviceIdentifier) == true
    }
}

public enum PhysicalDeviceRunStage: String, Equatable, Sendable {
    case preparing
    case signingSetup
    case building
    case installing
    case launching

    public var displayName: String {
        switch self {
        case .preparing: "実行前の設定を再確認しています…"
        case .signingSetup: "Xcodeで無料署名を設定しています…"
        case .building: "無料の開発用署名でビルドしています…"
        case .installing: "iPhoneへインストールしています…"
        case .launching: "iPhoneでアプリを起動しています…"
        }
    }
}

public struct PhysicalDeviceRunReport: Equatable, Sendable {
    public let deviceName: String
    public let productName: String
    public let bundleIdentifier: String
    public let finishedAt: Date
    public let deviceIdentifier: String
    /// The signing profile built into the installed app, for the expiry reminder (free accounts: about 7 days).
    public let profile: ProvisioningProfile?
    /// The Watch companion did not arrive (unreachable in devicectl, or missing from the built app): why.
    /// Nil when there is no Watch companion or it was reachable. The iPhone install still counts.
    public let watchProblem: String?

    public init(
        deviceName: String,
        productName: String,
        bundleIdentifier: String,
        finishedAt: Date = .now,
        deviceIdentifier: String = "",
        profile: ProvisioningProfile? = nil,
        watchProblem: String? = nil
    ) {
        self.deviceName = deviceName
        self.productName = productName
        self.bundleIdentifier = bundleIdentifier
        self.finishedAt = finishedAt
        self.deviceIdentifier = deviceIdentifier
        self.profile = profile
        self.watchProblem = watchProblem
    }
}

public protocol PhysicalDeviceProviding: Sendable {
    func listDevices() async throws -> [PhysicalAppleDevice]
    func inspect(rootPath: String, device: PhysicalAppleDevice) async throws -> PhysicalDeviceReadiness
    func run(
        rootPath: String,
        device: PhysicalAppleDevice,
        onStage: @escaping @Sendable (PhysicalDeviceRunStage) async -> Void
    ) async throws -> PhysicalDeviceRunReport
}
