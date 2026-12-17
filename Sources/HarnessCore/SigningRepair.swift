import Foundation

/// What the GUI signing repair needs to know. Foundation only: the driver that operates Xcode lives in HarnessApp,
/// the decisions about when to call it live here (2026-12-16, the user: pressing install must finish the install,
/// including a missing or expired profile and a team that was never set, without an approval card per step).
public struct SigningRepairRequest: Equatable, Sendable {
    public let containerURL: URL
    public let targetName: String?
    public let bundleIdentifier: String
    public let deviceName: String
    public let platform: AppleAppPlatform

    public init(containerURL: URL, targetName: String?, bundleIdentifier: String,
                deviceName: String, platform: AppleAppPlatform) {
        self.containerURL = containerURL
        self.targetName = targetName
        self.bundleIdentifier = bundleIdentifier
        self.deviceName = deviceName
        self.platform = platform
    }
}

/// Why the GUI repair stopped. The cases that need the person say so plainly; nothing here carries a team identifier
/// or an account name.
public enum SigningRepairError: LocalizedError, Equatable, Sendable {
    case accessibilityPermissionRequired
    case xcodeUnavailable
    case projectWindowNotFound
    case targetNotFound
    case signingTabNotFound
    case automaticSigningDisabled
    case teamSelectionAmbiguous
    case signInRequired
    case keychainPrompt
    case profileNotCreated
    case elementNotFound(step: String)
    case timedOut(step: String)

    public var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            "Xcodeの署名設定を自動で行うには、macOSのアクセシビリティ許可が必要です。システム設定でLocal Factoryを有効にしてから、もう一度押してください。"
        case .xcodeUnavailable:
            "Xcodeを開けませんでした。Xcodeのインストールを確認してください。"
        case .projectWindowNotFound:
            "Xcodeでプロジェクトのウィンドウが開きませんでした。"
        case .targetNotFound:
            "Xcodeの画面でアプリのターゲットが見つかりませんでした。"
        case .signingTabNotFound:
            "Xcodeの画面でSigning & Capabilitiesが見つかりませんでした。"
        case .automaticSigningDisabled:
            "XcodeでAutomatically manage signingを有効にできませんでした。"
        case .teamSelectionAmbiguous:
            "Personal Teamが複数あるため、自動では選べませんでした。Xcodeで使うTeamを選んでください。"
        case .signInRequired:
            "XcodeにApple Accountのサインインが必要です。XcodeのSettings > Accountsでサインインしてから、もう一度押してください。"
        case .keychainPrompt:
            "キーチェーンの確認画面が出たため止めました。確認を済ませてから、もう一度押してください。"
        case .profileNotCreated:
            "Xcodeを操作しても署名プロファイルが作られませんでした。"
        case .elementNotFound(let step):
            "Xcodeの画面で「\(step)」が見つかりませんでした。"
        case .timedOut(let step):
            "Xcodeの「\(step)」が時間内に終わらなかったため止めました。"
        }
    }
}

/// Operates Xcode's GUI to set the free signing up: select the target, confirm automatic signing, choose the one
/// Personal Team when none is chosen, and let Xcode create the profile. Reversible steps only, no approval cards;
/// a sign-in sheet, a keychain prompt, or several Personal Teams stop it with a typed error instead of guessing.
public protocol SigningRepairing: Sendable {
    func repairSigning(_ request: SigningRepairRequest) async throws
}

/// The outcome of preparing an install's signing, handed to the one CLI build that follows.
public struct SigningPreparation: Sendable {
    /// The team to pass on the xcodebuild command line, when the project still names none of its own.
    public let teamForBuild: String?
    public let repairAttempted: Bool
    /// Why the GUI repair did not verify, when it was attempted and fell short. The CLI build still runs once.
    public let repairProblem: String?
    /// Profiles set aside before the repair, to restore if the build then fails. Nil once a verified repair has
    /// replaced them: restoring the old ones beside the new profile would only confuse the next signing.
    public let retirement: ProvisioningProfileRetirement?

    public init(teamForBuild: String?, repairAttempted: Bool, repairProblem: String?,
                retirement: ProvisioningProfileRetirement?) {
        self.teamForBuild = teamForBuild
        self.repairAttempted = repairAttempted
        self.repairProblem = repairProblem
        self.retirement = retirement
    }
}

/// The signing preparation shared by the app-library install and the physical-device run, with its effects injected
/// so the order of operations is testable without Xcode: write the detected team into an unset project and re-read,
/// build straight away when the profile is valid (Xcode is not opened), otherwise set the old profiles aside, run
/// the GUI repair once, verify from the files (team present, profile renewed), and let the caller build once either
/// way. There is never a second repair in one install.
public struct SigningPreparer: Sendable {
    let repairer: (any SigningRepairing)?
    let detectedTeam: @Sendable () -> String?
    let profileStatus: @Sendable (String, String?) -> ProvisioningProfileStatus
    let retireProfiles: @Sendable (String) -> ProvisioningProfileRetirement
    let writeTeam: @Sendable (String, URL, URL) -> Bool

    public init(repairer: (any SigningRepairing)?) {
        self.init(
            repairer: repairer,
            detectedTeam: { SigningTeamDetector.team() },
            profileStatus: { ProvisioningProfileRenewal.status(bundleIdentifier: $0, team: $1) },
            retireProfiles: { ProvisioningProfileRenewal.retireExpiring(bundleIdentifier: $0) },
            writeTeam: { SigningTeamProjectWriter.write(team: $0, containerURL: $1, rootURL: $2) }
        )
    }

    init(repairer: (any SigningRepairing)?,
         detectedTeam: @escaping @Sendable () -> String?,
         profileStatus: @escaping @Sendable (String, String?) -> ProvisioningProfileStatus,
         retireProfiles: @escaping @Sendable (String) -> ProvisioningProfileRetirement,
         writeTeam: @escaping @Sendable (String, URL, URL) -> Bool) {
        self.repairer = repairer
        self.detectedTeam = detectedTeam
        self.profileStatus = profileStatus
        self.retireProfiles = retireProfiles
        self.writeTeam = writeTeam
    }

    public func prepare(
        containerURL: URL,
        rootURL: URL,
        targetName: String?,
        bundleIdentifier: String,
        deviceName: String,
        platform: AppleAppPlatform,
        currentTeam: String?,
        rereadTeam: @escaping @Sendable () async -> String?,
        onSigningSetup: @escaping @Sendable () async -> Void
    ) async -> SigningPreparation {
        var team = currentTeam
        var teamForBuild: String?
        if team == nil, let detected = detectedTeam() {
            if writeTeam(detected, containerURL, rootURL) {
                team = await rereadTeam()
            }
            // Written or not, this install signs with the detected team; the command line covers an unwritable file.
            teamForBuild = team == nil ? detected : nil
            team = team ?? detected
        }

        let before = profileStatus(bundleIdentifier, team)
        // A valid profile still cannot sign a build that names no team anywhere: that install needs the repair too.
        if case .valid = before, team != nil {
            return SigningPreparation(teamForBuild: teamForBuild, repairAttempted: false,
                                      repairProblem: nil, retirement: nil)
        }

        // Missing, expired, or expiring: set the old profiles aside so Xcode makes new ones instead of reusing them.
        let retirement = retireProfiles(bundleIdentifier)
        guard let repairer else {
            return SigningPreparation(teamForBuild: teamForBuild, repairAttempted: false,
                                      repairProblem: nil, retirement: retirement)
        }
        await onSigningSetup()
        do {
            try await repairer.repairSigning(SigningRepairRequest(
                containerURL: containerURL, targetName: targetName,
                bundleIdentifier: bundleIdentifier, deviceName: deviceName, platform: platform))
        } catch {
            return SigningPreparation(teamForBuild: teamForBuild, repairAttempted: true,
                                      repairProblem: error.localizedDescription, retirement: retirement)
        }
        // Verify from the files, not from the repairer's word: the team is in the project (or still passed for this
        // build) and a usable profile now exists, renewed past the one that was set aside.
        let reread = await rereadTeam()
        if let reread { team = reread; teamForBuild = nil }
        let after = profileStatus(bundleIdentifier, team)
        let renewed = after.isUsable
            && ((after.expiresAt ?? .distantPast) > (before.expiresAt ?? .distantPast)
                || (currentTeam == nil && reread != nil))
        if renewed {
            return SigningPreparation(teamForBuild: teamForBuild, repairAttempted: true,
                                      repairProblem: nil, retirement: nil)
        }
        return SigningPreparation(
            teamForBuild: teamForBuild, repairAttempted: true,
            repairProblem: SigningRepairError.profileNotCreated.localizedDescription,
            retirement: retirement)
    }
}
