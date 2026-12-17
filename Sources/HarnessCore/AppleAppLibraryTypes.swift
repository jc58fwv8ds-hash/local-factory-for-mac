import Foundation

public enum AppleAppPlatform: String, CaseIterable, Equatable, Hashable, Sendable {
    case iPhone
    case appleWatch

    public var displayName: String {
        switch self {
        case .iPhone: "iPhone"
        case .appleWatch: "Apple Watch"
        }
    }
}

public struct AppleAppSource: Equatable, Sendable {
    public let projectID: UUID
    public let projectName: String
    public let rootPath: String

    public init(projectID: UUID, projectName: String, rootPath: String) {
        self.projectID = projectID
        self.projectName = projectName
        self.rootPath = rootPath
    }
}

public enum WatchAppRelationship: String, Equatable, Sendable {
    case independent
    case requiresCompanion
    case watchOnly
}

public struct AppleAppBuildConfiguration: Equatable, Sendable {
    public let platform: AppleAppPlatform
    public let scheme: String
    public let productName: String
    public let bundleIdentifier: String?
    public let signingStyle: XcodeSigningStyle
    /// The DEVELOPMENT_TEAM value itself (validated), not just whether one exists: the install flow compares it with
    /// the keychain's team and with the provisioning profile's team (2026-12-16).
    public let developmentTeam: String?
    /// The Xcode target this configuration came from, for selecting it in Xcode's signing editor.
    public let targetName: String?
    public var hasDevelopmentTeam: Bool { developmentTeam != nil }
    public let watchRelationship: WatchAppRelationship?
    let companionBundleIdentifier: String?
    let targetBuildDirectory: String?
    let fullProductName: String?
    let appIconName: String?

    public init(
        platform: AppleAppPlatform,
        scheme: String,
        productName: String,
        bundleIdentifier: String?,
        signingStyle: XcodeSigningStyle,
        developmentTeam: String? = nil,
        targetName: String? = nil,
        watchRelationship: WatchAppRelationship? = nil
    ) {
        self.init(
            platform: platform,
            scheme: scheme,
            productName: productName,
            bundleIdentifier: bundleIdentifier,
            signingStyle: signingStyle,
            developmentTeam: developmentTeam,
            targetName: targetName,
            watchRelationship: watchRelationship,
            companionBundleIdentifier: nil,
            targetBuildDirectory: nil,
            fullProductName: nil,
            appIconName: nil
        )
    }

    init(
        platform: AppleAppPlatform,
        scheme: String,
        productName: String,
        bundleIdentifier: String?,
        signingStyle: XcodeSigningStyle,
        developmentTeam: String?,
        targetName: String?,
        watchRelationship: WatchAppRelationship?,
        companionBundleIdentifier: String?,
        targetBuildDirectory: String?,
        fullProductName: String?,
        appIconName: String?
    ) {
        self.platform = platform
        self.scheme = scheme
        self.productName = productName
        self.bundleIdentifier = bundleIdentifier
        self.signingStyle = signingStyle
        self.developmentTeam = developmentTeam
        self.targetName = targetName
        self.watchRelationship = watchRelationship
        self.companionBundleIdentifier = companionBundleIdentifier
        self.targetBuildDirectory = targetBuildDirectory
        self.fullProductName = fullProductName
        self.appIconName = appIconName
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

public struct InstallableAppleApp: Identifiable, Equatable, Sendable {
    public let id: String
    public let source: AppleAppSource
    public let container: XcodeProjectContainer
    public let scheme: String
    public let displayName: String
    public let configurations: [AppleAppBuildConfiguration]
    public let iconData: Data?

    public init(
        id: String,
        source: AppleAppSource,
        container: XcodeProjectContainer,
        scheme: String,
        displayName: String,
        configurations: [AppleAppBuildConfiguration],
        iconData: Data? = nil
    ) {
        self.id = id
        self.source = source
        self.container = container
        self.scheme = scheme
        self.displayName = displayName
        self.configurations = configurations
        self.iconData = iconData
    }

    public var supportedPlatforms: [AppleAppPlatform] {
        AppleAppPlatform.allCases.filter { configuration(for: $0) != nil }
    }

    /// What still blocks an install before it starts. A missing team is not here: the install itself sets the free
    /// signing up (2026-12-16), so it must not mark the tile as needing the user's setup.
    public var needsSigningSetup: Bool {
        configurations.contains {
            $0.signingStyle != .automatic
                || !$0.hasUsableBundleIdentifier
        }
    }

    public func configuration(for platform: AppleAppPlatform) -> AppleAppBuildConfiguration? {
        configurations.first { $0.platform == platform }
    }
}

public enum AppleAppInstallStage: String, Equatable, Sendable {
    case preparing
    case signingSetup
    case building
    case installing
    case launching

    public func displayName(for platform: AppleAppPlatform) -> String {
        switch self {
        case .preparing: "実行条件を確認しています…"
        case .signingSetup: "Xcodeで無料署名を設定しています…"
        case .building: "無料の開発用署名でビルドしています…"
        case .installing: "\(platform.displayName)へインストールしています…"
        case .launching: "\(platform.displayName)で起動しています…"
        }
    }
}

public struct AppleAppInstallReport: Equatable, Sendable {
    public let appName: String
    public let deviceName: String
    public let platform: AppleAppPlatform
    public let finishedAt: Date
    /// The device and the signing profile built into the installed app (nil for a Mac install), for the expiry reminder.
    public let deviceIdentifier: String
    public let profile: ProvisioningProfile?
    /// Installed, but it did not open on the device (for example a free account's developer not yet trusted on the iPhone):
    /// what the user should do. The install still counts, and its expiry is still recorded.
    public let launchProblem: String?
    /// The Watch companion did not arrive (unreachable in devicectl, or missing from the built app): why.
    /// Nil when there is no Watch companion, it was reachable, or this install was the Watch side itself.
    /// The iPhone install still counts, but the result must be reported split (2026-12-16).
    public let watchProblem: String?

    public init(
        appName: String,
        deviceName: String,
        platform: AppleAppPlatform,
        finishedAt: Date = .now,
        deviceIdentifier: String = "",
        profile: ProvisioningProfile? = nil,
        launchProblem: String? = nil,
        watchProblem: String? = nil
    ) {
        self.appName = appName
        self.deviceName = deviceName
        self.platform = platform
        self.finishedAt = finishedAt
        self.deviceIdentifier = deviceIdentifier
        self.profile = profile
        self.launchProblem = launchProblem
        self.watchProblem = watchProblem
    }
}

public protocol AppleAppLibraryProviding: Sendable {
    func discoverApps(in sources: [AppleAppSource]) async throws -> [InstallableAppleApp]
    func listDevices() async throws -> [PhysicalAppleDevice]
    func install(
        _ app: InstallableAppleApp,
        on device: PhysicalAppleDevice,
        onStage: @escaping @Sendable (AppleAppInstallStage) async -> Void
    ) async throws -> AppleAppInstallReport
}
