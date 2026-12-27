import Foundation

public enum PhysicalDeviceBuildFailure: String, Equatable, Sendable {
    case accountMissing
    case teamMissing
    case certificateMissing
    case provisioningFailed
    case destinationUnavailable
    case deviceLocked
    case codeError
    case generic

    public var guidance: String {
        switch self {
        case .accountMissing:
            "XcodeのSettings > Accountsで無料のApple Accountを追加してください。"
        case .teamMissing:
            "XcodeのSigning & CapabilitiesでTeamにPersonal Teamを選択してください。"
        case .certificateMissing:
            "XcodeのAccountsでPersonal Teamを選び、Manage CertificatesからApple Development証明書を作成してください。"
        case .provisioningFailed:
            "Automatic SigningとBundle Identifierを確認してから、もう一度実行してください。"
        case .destinationUnavailable:
            "iPhoneをUSBで接続し、ロックを解除して「信頼」を確認してください。"
        case .deviceLocked:
            "iPhoneのロックを解除したまま、もう一度実行してください。"
        case .codeError:
            "コードにエラーがあり、iPhone 向けにビルドできませんでした。チャットに「直して」と書けば、Local Factory が直します。"
        case .generic:
            "Xcodeでプロジェクトを開き、Signing & Capabilitiesの警告を確認してください。"
        }
    }
}

public enum PhysicalDeviceBuildFailureClassifier {
    /// True when some line of `text` contains both `phrase` and `errorMarker` (2026-12-28, see
    /// eval/coverage-audit-20261227/BUILD-FAILURE-MISCLASSIFICATION-SWEEP-20261228.md): a whole-string
    /// `.contains` check cannot tell an innocuous info line ("Selected provisioning profile: ...", "Signing
    /// certificate \"...\" selected automatically") from a real failure mentioning the same words, because a
    /// real xcodebuild log for ANY failure still prints that info line earlier, unrelated to the real cause.
    /// Requiring both words on the SAME line is cheap and matches how xcodebuild actually marks a real
    /// problem (an `error:` token on that specific line), without needing a second hardcoded phrase per case.
    private static func sameLine(in text: String, contains phrase: String, and errorMarker: String = "error:") -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: false).contains { line in
            let lowered = line.lowercased()
            return lowered.contains(phrase) && lowered.contains(errorMarker)
        }
    }

    public static func classify(_ output: String) -> PhysicalDeviceBuildFailure {
        let value = output.lowercased()
        // 2026-12-28 (false-success/misclassification sweep, see
        // eval/coverage-audit-20261227/BUILD-FAILURE-MISCLASSIFICATION-FIX-20261228.md): checked FIRST, not
        // last. A real xcodebuild run only reaches the compiler after signing/account/destination resolution
        // already succeeded for that attempt -- a genuine `.swift:`/`.m:`/`.c:` compiler diagnostic cannot
        // coexist in a real log with an actual account/team/certificate/destination failure (those stop the
        // build before any CompileSwift step runs). But the reverse is common: a real compile-error log's
        // earlier boilerplate (signing resolution, "Selected provisioning profile: ...") can innocuously
        // contain "provisioning profile" or other signing-related words, which used to make this function
        // misclassify a genuine, unfixable-by-retry compile error as provisioningFailed (retryable) -- wasting
        // the retry budget on a cause retrying can never fix, and showing the wrong guidance text to the
        // person (told to check Signing & Capabilities instead of being told to say "直して").
        if value.contains(": error:") && (value.contains(".swift:") || value.contains(".m:") || value.contains(".c:")) {
            return .codeError
        }
        // Xcode 27: `No Account for Team "…". Add a new account in Accounts settings` (2026-10-18, a real iPhone).
        if value.contains("no accounts") || value.contains("add an account") || value.contains("no account for team")
            || value.contains("add a new account") {
            return .accountMissing
        }
        if value.contains("requires a development team")
            || value.contains("development team is required") {
            return .teamMissing
        }
        // "signing certificate \"" alone also matches a successful "Signing certificate \"X\" selected
        // automatically" info line that precedes every build, failure or not -- requiring "error:" on that
        // same line (2026-12-28) distinguishes the real "No signing certificate \"X\" found" failure wording
        // (already covered unconditionally by "no signing certificate" above) from that innocuous info line.
        if value.contains("no signing certificate")
            || sameLine(in: output, contains: "signing certificate \"") {
            return .certificateMissing
        }
        if value.contains("device is locked") || value.contains("locked device") {
            return .deviceLocked
        }
        if value.contains("destination")
            && (value.contains("not found") || value.contains("unavailable")) {
            return .destinationUnavailable
        }
        // Same reasoning as the certificate check above: "provisioning profile" alone also matches the
        // "Selected provisioning profile: ..." info line present before every build attempt, so a build that
        // fails for a genuinely unrelated, uncategorized reason (e.g. a linker error) was being misclassified
        // as provisioningFailed (retryable) purely because that innocuous line exists earlier in the same
        // log -- wasting the retry budget on a cause retrying cannot fix. "failed to register bundle
        // identifier" is left unconditional (it is itself already an unambiguous failure phrase).
        if sameLine(in: output, contains: "provisioning profile")
            || value.contains("failed to register bundle identifier") {
            return .provisioningFailed
        }
        return .generic
    }
}

public enum PhysicalDeviceServiceError: LocalizedError, Equatable, Sendable {
    case xcodeUnavailable
    case deviceServiceUnavailable
    case projectUnavailable
    case schemeUnavailable
    case settingsUnavailable
    case invalidDevice
    case notReady(PhysicalDeviceSetupRequirement)
    case signingSetupFailed(String)
    case signingProfileMissing
    /// See AppleAppLibraryError.iconMissing: no icon asset, so nothing is installed.
    case iconMissing(AppIconProblem, attempts: Int, alreadyStopped: Bool)
    case buildFailed(PhysicalDeviceBuildFailure, rawLog: String? = nil)
    case appProductUnavailable
    case installFailed(String? = nil)
    case launchFailed(String? = nil)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .xcodeUnavailable:
            "Xcodeの開発ツールを実行できません。Xcodeの初期設定を確認してください。"
        case .deviceServiceUnavailable:
            "iPhoneの接続情報を取得できません。USB接続とロック解除を確認してください。"
        case .projectUnavailable:
            "接続フォルダ内にXcodeプロジェクトが見つかりません。"
        case .schemeUnavailable:
            "共有されたXcode schemeが見つかりません。XcodeでschemeをSharedにしてください。"
        case .settingsUnavailable:
            "iOSアプリのビルド設定を安全に読み取れませんでした。"
        case .invalidDevice:
            "選択したiPhoneの実行用ハンドルが不正です。一覧を更新してください。"
        case let .notReady(requirement):
            "「\(requirement.title)」の設定が必要です。Xcode設定を開いて確認してください。"
        case .signingSetupFailed(let reason):
            "無料署名を自動で設定できませんでした。\(reason)"
        case .signingProfileMissing:
            "ビルドは終わりましたが、署名プロファイルが入っていないためインストールしませんでした。もう一度押してください。"
        case let .iconMissing(problem, attempts, _):
            problem.message + (attempts >= InstallFailureBudget.limit
                ? "同じ失敗が\(InstallFailureBudget.limit)回続いたため、再試行を止めました。直してからもう一度押してください。"
                : "")
        case let .buildFailed(reason, rawLog):
            "実機向けビルドを完了できませんでした。\(reason.guidance)" + (rawLog.map { "(詳細: \($0))" } ?? "")
        case .appProductUnavailable:
            "ビルド済みアプリを安全な一時領域内で確認できませんでした。"
        case let .installFailed(reason):
            "iPhoneへアプリをインストールできませんでした。接続、空き容量、署名を確認してください。"
                + (reason.map { "(理由: \($0))" } ?? "")
        case .launchFailed(let reason):
            "インストールは完了しましたが、iPhoneでアプリを起動できませんでした。" + (reason.map { "理由: " + $0 } ?? "")
        case .timedOut:
            "実機操作が3分で完了しなかったため停止しました。"
        }
    }
}
