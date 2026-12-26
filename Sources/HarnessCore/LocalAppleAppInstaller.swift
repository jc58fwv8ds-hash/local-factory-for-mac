import Foundation

struct LocalAppleAppInstaller: Sendable {
    let preparationProvider: any DevicePreparationProviding
    private let signingPreparer: SigningPreparer
    // Read from LocalAppleAppInstaller+Build.swift's iconError(); widened for that, nothing outside the module
    // could reach it either way.
    let failureBudget: InstallFailureBudget
    // Read from LocalAppleAppInstaller+Build.swift's watchProblem(); same widening as failureBudget above.
    let deviceLister: @Sendable () async throws -> [PhysicalAppleDevice]

    init(preparationProvider: any DevicePreparationProviding = LocalDevicePreparationService(),
         signingRepairer: (any SigningRepairing)? = nil,
         failureBudget: InstallFailureBudget = .shared,
         deviceLister: @escaping @Sendable () async throws -> [PhysicalAppleDevice] = {
             try await LocalAppleDeviceInventoryService().listDevices()
         }) {
        self.preparationProvider = preparationProvider
        self.signingPreparer = SigningPreparer(repairer: signingRepairer)
        self.failureBudget = failureBudget
        self.deviceLister = deviceLister
    }
    private let locator = XcodeProjectLocator()
    // Read from LocalAppleAppInstaller+Build.swift's xcodeEnvironment()/deviceEnvironment(); same widening as above.
    let environmentResolver = XcodeCommandEnvironmentResolver()
    // Read from LocalAppleAppInstaller+Build.swift's run(); same widening as above.
    let runner = BoundedCommandRunner(
        timeout: .seconds(180),
        maximumOutputBytes: 2_000_000
    )
    // Read from LocalAppleAppInstaller+Build.swift's run(); same widening as above.
    static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")

    func install(
        _ app: InstallableAppleApp,
        on device: PhysicalAppleDevice,
        onStage: @escaping @Sendable (AppleAppInstallStage) async -> Void
    ) async throws -> AppleAppInstallReport {
        guard let selected = app.configuration(for: device.platform) else {
            throw AppleAppLibraryError.incompatibleDevice
        }
        try validateIdentifier(device.deviceIdentifier)
        try validateIdentifier(device.destinationIdentifier)
        // A device devicectl lists as unavailable cannot receive anything; say so before building (2026-12-16).
        guard device.reachability != .unavailable else {
            throw AppleAppLibraryError.installFailed(
                device.platform,
                reason: "devicectlでunavailableです" + (device.reachabilityDetail.map { "(\($0))" } ?? ""))
        }

        let rootURL = URL(fileURLWithPath: app.source.rootPath)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard locator.locate(rootPath: rootURL.path) == app.container else {
            throw AppleAppLibraryError.invalidSelection
        }
        let derivedDataURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("HarnessAppInstall-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: derivedDataURL) }

        await onStage(.preparing)
        let environment = try await xcodeEnvironment()
        let setup = try await run(
            ["xcodebuild", "-checkFirstLaunchStatus"],
            rootURL: rootURL,
            environment: environment
        )
        guard setup.exitCode == 0 else { throw AppleAppLibraryError.xcodeUnavailable }

        let current = try await readConfiguration(
            app: app, selected: selected, device: device,
            rootURL: rootURL, derivedDataURL: derivedDataURL, environment: environment)
        let observation = try await preparationProvider.inspect(deviceIdentifier: device.deviceIdentifier)
        guard observation.isReady(for: device.deviceIdentifier) else {
            throw DevicePreparationError.notReady(observation)
        }
        try validateReadiness(configuration: current)
        // No icon asset, no install (2026-12-16): checked before signing and building, so an icon-less app is
        // never put on the device and the same failure stops after the repair budget instead of looping.
        try validateIconAssets(app: app, configuration: current, device: device, rootURL: rootURL)
        // Team and profile are set up here, not asked of the user (2026-12-16): a missing team is written from the
        // keychain's certificate, and a missing/expired/expiring profile sends Xcode's GUI repair in once. Either
        // way exactly one CLI build follows.
        let signing = await signingPreparer.prepare(
            containerURL: rootURL.appendingPathComponent(app.container.relativePath, isDirectory: true),
            rootURL: rootURL,
            targetName: current.targetName ?? current.productName,
            bundleIdentifier: current.bundleIdentifier ?? "",
            deviceName: device.name,
            platform: device.platform,
            currentTeam: current.developmentTeam,
            rereadTeam: { [self] in
                (try? await readConfiguration(app: app, selected: selected, device: device, rootURL: rootURL,
                                              derivedDataURL: derivedDataURL, environment: environment))?
                    .developmentTeam
            },
            onSigningSetup: { await onStage(.signingSetup) }
        )

        await onStage(.building)
        let build = try await run(
            buildArguments(
                app: app,
                configuration: current,
                device: device,
                derivedDataURL: derivedDataURL
            ) + (signing.teamForBuild.map { ["DEVELOPMENT_TEAM=\($0)"] } ?? []),
            rootURL: rootURL,
            environment: environment
        )
        guard build.exitCode == 0 else {
            signing.retirement?.restore()
            if let problem = signing.repairProblem {
                throw AppleAppLibraryError.signingSetupFailed(problem)
            }
            throw AppleAppLibraryError.buildFailed(
                PhysicalDeviceBuildFailureClassifier.classify(build.output)
            )
        }

        let appURL = try builtAppURL(
            configuration: current,
            derivedDataURL: derivedDataURL
        )
        let bundleIdentifier = try verifiedBundleIdentifier(
            appURL: appURL,
            expected: current.bundleIdentifier
        )
        // A build without a usable profile must not be installed as if it had succeeded (2026-12-16).
        guard let profile = ProvisioningProfileReader.read(appURL: appURL), profile.expiresAt > Date() else {
            signing.retirement?.restore()
            throw AppleAppLibraryError.signingProfileMissing
        }
        // The built .app itself must carry the icon, whatever the project promised (2026-12-16).
        if let problem = AppIconInstallGuard.builtAppProblem(appURL: appURL, appIconName: current.appIconName) {
            signing.retirement?.restore()
            throw iconError(problem, app: app, device: device)
        }
        // A Watch companion that cannot be reached is reported split, never as plain success (2026-12-16).
        let watchProblem = await watchProblem(app: app, device: device, appURL: appURL)
        let deviceEnvironment = try await deviceEnvironment()

        await onStage(.installing)
        // A Watch is reached over Wi-Fi and its link comes and goes (2026-11-04: the same Watch answered one minute after a
        // failed install), so it gets three tries; the device's own words are kept for the message.
        let tries = device.platform == .appleWatch ? 3 : 1
        var installed = try await run(installArguments(device: device, appURL: appURL), rootURL: nil, environment: deviceEnvironment)
        for _ in 1..<tries where installed.exitCode != 0 {
            try await Task.sleep(for: .seconds(10))
            installed = try await run(installArguments(device: device, appURL: appURL), rootURL: nil, environment: deviceEnvironment)
        }
        guard installed.exitCode == 0 else {
            throw AppleAppLibraryError.installFailed(device.platform, reason: Self.installProblem(installed.output))
        }

        await onStage(.launching)
        let launched = try await run(
            [
                "devicectl", "device", "process", "launch",
                "--device", device.deviceIdentifier, bundleIdentifier,
                "--terminate-existing", "--activate", "--quiet"
            ],
            rootURL: nil,
            environment: deviceEnvironment
        )
        failureBudget.recordSuccess(keyPrefix: InstallFailureBudget.keyPrefix(
            appKey: app.source.rootPath, deviceIdentifier: device.deviceIdentifier))
        return AppleAppInstallReport(
            appName: app.displayName,
            deviceName: device.name,
            platform: device.platform,
            deviceIdentifier: device.deviceIdentifier,
            profile: profile,
            launchProblem: launched.exitCode == 0 ? nil : Self.launchProblem(launched.output, platform: device.platform),
            watchProblem: watchProblem
        )
    }

    /// Why an installed app did not open. A free account's first install on an iPhone is refused until the user trusts the
    /// developer on the device (2026-10-18: "its profile has not been explicitly trusted by the user").
    static func launchProblem(_ output: String, platform: AppleAppPlatform) -> String {
        if output.contains("explicitly trusted") || output.contains("invalid code signature") {
            return "\(platform.displayName)に入りましたが、まだ開けません。\(platform.displayName)の「設定」→「一般」→「VPNとデバイス管理」で、"
                + "デベロッパAppの「Apple Development」を選んで「信頼」を押してください(初めの 1 回だけ)。"
        }
        return AppleAppLibraryError.launchFailed(platform).localizedDescription
    }
}
