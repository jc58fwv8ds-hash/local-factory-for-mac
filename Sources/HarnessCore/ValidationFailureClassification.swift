import Foundation

public enum ValidationFailureDomain: String, Equatable, Hashable, Sendable {
    case implementation
    case testBehavior
    case toolchain
    case simulator
    case signing
    case dependency
    case resources
    case sandboxRestricted
    case mixed
    case unknown

    public var permitsCodeChanges: Bool {
        self == .implementation || self == .testBehavior
    }

    /// The failure is in the verification environment, not the code (2026-12-12: an isolated xcodebuild cannot
    /// evaluate a local package's manifest — nested sandbox — so every such project stopped the whole queue).
    /// An autonomous run notes it as unverified and keeps going instead of stopping.
    public var isEnvironmentOnly: Bool {
        switch self {
        case .toolchain, .simulator, .signing, .dependency, .resources, .sandboxRestricted: true
        case .implementation, .testBehavior, .mixed, .unknown: false
        }
    }

    public var title: String {
        switch self {
        case .implementation: "コード内の原因候補を確認しました"
        case .testBehavior: "テスト結果の不一致を確認しました"
        case .toolchain: "Xcode・開発ツールの準備が必要です"
        case .simulator: "Simulatorの準備が必要です"
        case .signing: "署名設定の確認が必要です"
        case .dependency: "依存関係または通信の復旧が必要です"
        case .resources: "Macの空き容量またはメモリの確認が必要です"
        case .sandboxRestricted: "検証環境の書き込み制限が原因です（コードの問題ではありません）"
        case .mixed: "コードと実行環境の問題が混ざっています"
        case .unknown: "原因の種類をまだ安全に特定できません"
        }
    }

    public var nextAction: String {
        switch self {
        case .implementation:
            "表示されたソースだけを小さく修正し、同じビルドとテストをやり直します。"
        case .testBehavior:
            "失敗したテストの期待値と実際の動作を照合し、小さく修正して再検証します。"
        case .toolchain:
            "Xcodeの初回設定、ライセンス、Command Line Toolsを確認してから再検証します。"
        case .simulator:
            "XcodeのComponentsと利用できるiPhone Simulatorを確認してから再検証します。"
        case .signing:
            "XcodeのSigning & CapabilitiesでAutomatic SigningとTeamを確認してから再検証します。"
        case .dependency:
            "通信状態と依存パッケージの取得状態を確認し、同じ検証をやり直します。"
        case .resources:
            "起動ディスクの空き容量と使用中のアプリを確認し、余裕を作ってから再検証します。"
        case .sandboxRestricted:
            "Local Factory側の検証環境の設定を確認してください。ソースコードを直しても解決しません。同じ内容で再検証すれば直ることもあります。"
        case .mixed:
            "先に実行環境を直して再検証し、残ったコードの問題だけを修正対象にします。"
        case .unknown:
            "エラー出力を確認して同じ検証をもう一度行い、原因が再現してから修正を決めます。"
        }
    }
}

public struct ValidationFailureAssessment: Equatable, Sendable {
    public let domain: ValidationFailureDomain

    public init(domain: ValidationFailureDomain) {
        self.domain = domain
    }

    public var permitsCodeChanges: Bool { domain.permitsCodeChanges }
    public var title: String { domain.title }
    public var nextAction: String { domain.nextAction }
}

public enum ValidationFailureClassifier {
    private static let maximumInspectedCharacters = 120_000

    public static func classify(
        report: ProjectValidationReport,
        analysis: BuildFailureAnalysis?
    ) -> ValidationFailureAssessment {
        guard !report.succeeded else {
            return ValidationFailureAssessment(domain: .unknown)
        }
        let output = boundedOutput(report).lowercased()
        let environmentDomains = detectedEnvironmentDomains(in: output)
        let hasImplementation = analysis?.diagnostics.isEmpty == false
        let hasFailedTestKind = report.checks.contains {
            !$0.succeeded && ($0.kind == .test || $0.kind == .xcodeTest)
        }
        let hasTestBehavior = hasFailedTestKind && containsAny(output, testMarkers)

        if environmentDomains.count > 1
            || (!environmentDomains.isEmpty && (hasImplementation || hasTestBehavior)) {
            return ValidationFailureAssessment(domain: .mixed)
        }
        if let environment = environmentDomains.first {
            return ValidationFailureAssessment(domain: environment)
        }
        if hasImplementation {
            return ValidationFailureAssessment(domain: .implementation)
        }
        if hasFailedTestKind {
            return ValidationFailureAssessment(domain: .testBehavior)
        }
        return ValidationFailureAssessment(domain: .unknown)
    }

    private static func detectedEnvironmentDomains(
        in output: String
    ) -> Set<ValidationFailureDomain> {
        var domains = Set<ValidationFailureDomain>()
        if containsAny(output, toolchainMarkers) { domains.insert(.toolchain) }
        if containsAny(output, simulatorMarkers) { domains.insert(.simulator) }
        if containsAny(output, signingMarkers) { domains.insert(.signing) }
        // "provisioning profile" alone also matches the "Selected provisioning profile: ..." info line that
        // precedes every build attempt, success or fail (2026-12-28, see
        // eval/coverage-audit-20261227/VALIDATION-FAILURE-CLASSIFIER-SWEEP-20261228.md): a genuinely
        // code-only failure (e.g. a real compile error, with no actual signing problem) was wrongly combined
        // into .mixed -- which blocks permitsCodeChanges -- purely because that innocuous line is present.
        // Requiring "error:" on the SAME line (not just anywhere in the output) distinguishes it from a real
        // signing failure without adding a second hardcoded phrase, the same principle used for
        // PhysicalDeviceBuildFailureClassifier's identical bug.
        if sameLineContainsBoth(output, "provisioning profile", "error:") { domains.insert(.signing) }
        if containsAny(output, dependencyMarkers) { domains.insert(.dependency) }
        if containsAny(output, resourceMarkers) { domains.insert(.resources) }
        // "Operation not permitted" alone is too generic; require it alongside a cache/sandbox signal so an
        // unrelated permission bug in the user's own code is not mistaken for this.
        if output.contains("operation not permitted"), containsAny(output, sandboxMarkers) {
            domains.insert(.sandboxRestricted)
        }
        // 2026-12-24, a package whose address is gone: Xcode names only the Git command that failed. The same first words also
        // stand before a manifest with a mistake in it and before what the sandbox forbids; those are not this.
        if domains.isEmpty, output.contains("could not resolve package dependencies"), containsAny(output, ["git command '", "git repository"]) {
            domains.insert(.dependency)
        }
        return domains
    }

    private static func boundedOutput(_ report: ProjectValidationReport) -> String {
        let combined = report.checks.filter { !$0.succeeded }.map(\.output)
            .joined(separator: "\n")
        guard combined.count > maximumInspectedCharacters else { return combined }
        let half = maximumInspectedCharacters / 2
        return String(combined.prefix(half)) + "\n" + String(combined.suffix(half))
    }

    private static func containsAny(_ value: String, _ markers: [String]) -> Bool {
        markers.contains { value.contains($0) }
    }

    /// `text` is already lowercased by the caller (`classify`'s `output`). True when some line contains
    /// both `a` and `b` -- see the call site's comment for why a whole-output `.contains` is not enough.
    private static func sameLineContainsBoth(_ text: String, _ a: String, _ b: String) -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: false).contains { $0.contains(a) && $0.contains(b) }
    }

    private static let toolchainMarkers = [
        "invalid active developer path", "xcode license", "xcode-select",
        "unable to find utility \"xcodebuild\"", "sdk cannot be located",
        "xcodeの初回セットアップ", "command line tools",
        "テストの実行を確認できませんでした"
    ]
    // 2026-12-28: "coresimulator" removed -- it is the simulator service's own name, present in routine
    // informational log lines (e.g. "CoreSimulatorService: booted iPhone ...") on essentially every
    // simulator-based test run whether it passes or fails, not a failure phrase on its own. The genuine
    // simulator-failure wordings below ("unable to find a destination", "no available devices", "simulator
    // is not available") are untouched and already cover the real cases this classifier has tests for.
    private static let simulatorMarkers = [
        "unable to find a destination", "no available devices",
        "simulator is not available", "利用できるiphone simulator",
        "simulatorを確認できません"
    ]
    // "provisioning profile" moved out (2026-12-28): see detectedEnvironmentDomains's sameLineContainsBoth
    // call -- it needed a same-line "error:" requirement to stop matching the innocuous info line, which a
    // flat whole-output marker list like this one cannot express.
    private static let signingMarkers = [
        "requires a development team", "no signing certificate",
        "code signing is required", "failed to register bundle identifier"
    ]
    private static let dependencyMarkers = [
        "failed to clone repository", "could not resolve host",
        "network connection was lost", "internet connection appears to be offline",
        "package resolution failed", "failed fetching"
    ]
    private static let resourceMarkers = [
        "no space left on device", "disk full", "out of memory",
        "cannot allocate memory", "too many open files"
    ]
    private static let sandboxMarkers = [
        "org.swift.swiftpm", "library/caches", "sandbox-exec",
        "deny(1) file-write", "deny file-write"
    ]
    private static let testMarkers = [
        "xctassert", "test run failed", "test case '", " tests failed",
        "test failed", "exited with unexpected signal"
    ]
}
