import Foundation

public struct LocalPhysicalDeviceService: PhysicalDeviceProviding, Sendable {
    private let locator = XcodeProjectLocator()
    // Read from LocalPhysicalDeviceService+Build.swift's environment(for:); same widening as the properties below.
    let environmentResolver = XcodeCommandEnvironmentResolver()
    // Read from LocalPhysicalDeviceService+Build.swift's watchProblem() too; widened for that, nothing outside the
    // module could reach either either way.
    let deviceInventory = LocalAppleDeviceInventoryService()
    private let preparationProvider: any DevicePreparationProviding
    private let signingPreparer: SigningPreparer
    // Read from LocalPhysicalDeviceService+Build.swift's iconError() too; same widening as deviceInventory above.
    let failureBudget: InstallFailureBudget
    /// Bounded retry around the install+launch step only (2026-12-27): see
    /// PhysicalDeviceInstallLaunchRetry.swift. Injectable so tests can use a near-instant backoff/sleep instead
    /// of waiting real seconds.
    let installLaunchRetrier: PhysicalDeviceInstallLaunchRetrier
    /// Confirms a launch survives past devicectl's own exit code (2026-12-27): see
    /// LaunchLivenessCheck.swift. Injectable so tests can use a near-instant sleep.
    let launchLivenessChecker: LaunchLivenessChecker
    // Read from LocalPhysicalDeviceService+Build.swift's run(arguments:...); same widening as the properties above.
    let runner = BoundedCommandRunner(timeout: .seconds(180), maximumOutputBytes: 2_000_000)
    // Read from LocalPhysicalDeviceService+Build.swift's run(arguments:...) too; same widening as above.
    static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")

    public init(preparationProvider: any DevicePreparationProviding = LocalDevicePreparationService(),
                signingRepairer: (any SigningRepairing)? = nil,
                failureBudget: InstallFailureBudget = .shared,
                installLaunchRetrier: PhysicalDeviceInstallLaunchRetrier = PhysicalDeviceInstallLaunchRetrier(),
                launchLivenessChecker: LaunchLivenessChecker = LaunchLivenessChecker()) {
        self.preparationProvider = preparationProvider
        self.signingPreparer = SigningPreparer(repairer: signingRepairer)
        self.failureBudget = failureBudget
        self.installLaunchRetrier = installLaunchRetrier
        self.launchLivenessChecker = launchLivenessChecker
    }

    /// A team the install can sign with without asking the user: the project's, the keychain's, or one the GUI
    /// repair will select in Xcode (2026-12-16).
    private func teamAvailable(for configuration: PhysicalDeviceProjectConfiguration) -> Bool {
        configuration.hasDevelopmentTeam || SigningTeamDetector.team() != nil || signingPreparer.repairer != nil
    }

    public func listDevices() async throws -> [PhysicalAppleDevice] {
        try await deviceInventory.listDevices().filter { $0.platform == .iPhone }
    }

    public func inspect(rootPath: String, device: PhysicalAppleDevice) async throws -> PhysicalDeviceReadiness {
        let derivedDataURL = temporaryDerivedDataURL()
        defer { try? FileManager.default.removeItem(at: derivedDataURL) }
        let prepared = try await prepare(rootPath: rootPath, device: device, derivedDataURL: derivedDataURL)
        let observation = try await preparationProvider.inspect(deviceIdentifier: device.deviceIdentifier)
        return PhysicalDeviceReadinessEvaluator.evaluate(
            device: device,
            project: prepared.configuration,
            preparation: observation,
            automaticTeamAvailable: teamAvailable(for: prepared.configuration)
        )
    }

    public func run(
        rootPath: String,
        device: PhysicalAppleDevice,
        onStage: @escaping @Sendable (PhysicalDeviceRunStage) async -> Void
    ) async throws -> PhysicalDeviceRunReport {
        try validateIdentifier(device.deviceIdentifier)
        try validateIdentifier(device.destinationIdentifier)
        guard device.reachability != .unavailable else {
            throw PhysicalDeviceServiceError.installFailed(
                "devicectlでunavailableです" + (device.reachabilityDetail.map { "(\($0))" } ?? ""))
        }
        let derivedDataURL = temporaryDerivedDataURL()
        defer { try? FileManager.default.removeItem(at: derivedDataURL) }

        await onStage(.preparing)
        let prepared = try await prepare(rootPath: rootPath, device: device, derivedDataURL: derivedDataURL)
        let observation = try await preparationProvider.inspect(deviceIdentifier: device.deviceIdentifier)
        guard observation.isReady(for: device.deviceIdentifier) else {
            throw DevicePreparationError.notReady(observation)
        }
        let readiness = PhysicalDeviceReadinessEvaluator.evaluate(
            device: device,
            project: prepared.configuration,
            preparation: observation,
            automaticTeamAvailable: teamAvailable(for: prepared.configuration)
        )
        if let requirement = readiness.requirements.first {
            throw PhysicalDeviceServiceError.notReady(requirement)
        }
        // No icon asset, no install (2026-12-16), on this path too. First the deterministic repair:
        // a designated AppIcon.png already in the project is put into each app target's catalog
        // (Watch included) and ASSETCATALOG_COMPILER_APPICON_NAME is written where missing; the
        // guard then re-checks, and only a project the repair could not fix stops here.
        let iconProblem = AppIconInstallGuard.projectProblem(
            rootURL: prepared.rootURL, appIconName: prepared.configuration.appIconName)
        let iconRepaired = AppIconProjectRepairer.repair(
            rootURL: prepared.rootURL,
            containerURL: prepared.rootURL.appendingPathComponent(
                prepared.container.relativePath, isDirectory: true),
            appIconName: prepared.configuration.appIconName)
        if iconProblem != nil {
            let effectiveName = (prepared.configuration.appIconName?.isEmpty == false)
                ? prepared.configuration.appIconName
                : (iconRepaired ? "AppIcon" : nil)
            if let remaining = AppIconInstallGuard.projectProblem(
                rootURL: prepared.rootURL, appIconName: effectiveName) {
                throw iconError(remaining, rootPath: rootPath, device: device)
            }
        }

        // Team and profile are set up here, not asked of the user (2026-12-16): see SigningPreparer. Exactly one
        // CLI build follows, whatever the repair did.
        let signing = await signingPreparer.prepare(
            containerURL: prepared.rootURL.appendingPathComponent(prepared.container.relativePath, isDirectory: true),
            rootURL: prepared.rootURL,
            targetName: prepared.configuration.targetName ?? prepared.configuration.productName,
            bundleIdentifier: prepared.configuration.bundleIdentifier ?? "",
            deviceName: device.name,
            platform: .iPhone,
            currentTeam: prepared.configuration.developmentTeam,
            rereadTeam: { [self] in
                (try? await readConfiguration(container: prepared.container, scheme: prepared.configuration.scheme,
                                              device: device, rootURL: prepared.rootURL,
                                              derivedDataURL: derivedDataURL, environment: prepared.environment))?
                    .developmentTeam
            },
            onSigningSetup: { await onStage(.signingSetup) }
        )
        await onStage(.building)
        // Computed from local profile-cache state only, before the build is attempted at all (2026-12-27,
        // eval/realistic21-20261227) -- never from the build's own output, so it is available even if the
        // build never produces any output to read.
        let preflight = ProvisioningProfilePreflight.summary(
            bundleIdentifier: prepared.configuration.bundleIdentifier ?? "", team: signing.teamForBuild)
        try await signedBuild(prepared: prepared, device: device, signing: signing,
                              derivedDataURL: derivedDataURL, preflight: preflight)

        let appURL = try builtAppURL(
            configuration: prepared.configuration,
            derivedDataURL: derivedDataURL
        )
        let bundleIdentifier = try bundleIdentifier(
            appURL: appURL,
            expected: prepared.configuration.bundleIdentifier
        )
        // A build without a usable profile must not be installed as if it had succeeded (2026-12-16).
        guard let profile = ProvisioningProfileReader.read(appURL: appURL), profile.expiresAt > Date() else {
            signing.retirement?.restore()
            throw PhysicalDeviceServiceError.signingProfileMissing
        }
        if let problem = AppIconInstallGuard.builtAppProblem(
            appURL: appURL, appIconName: prepared.configuration.appIconName) {
            signing.retirement?.restore()
            throw iconError(problem, rootPath: rootPath, device: device)
        }
        // A Watch companion inside the built app that devicectl cannot reach is reported, not ignored (2026-12-16).
        let watchProblem = await watchProblem(appURL: appURL)
        let deviceEnvironment = try await environment(for: "devicectl")

        // Install+launch only (2026-12-27): bounded, classified retry -- see PhysicalDeviceInstallLaunchRetry.swift
        // for why build/signing/icon failures above never reach this retrier (they're code/project problems a
        // retry of the identical devicectl command cannot fix; only this device-communication step gets one).
        let outcome = await installLaunchRetrier.run(
            attempt: { [self] _ in
                await onStage(.installing)
                do {
                    let installResult = try await run(
                        arguments: [
                            "devicectl", "device", "install", "app",
                            "--device", device.deviceIdentifier, appURL.path, "--quiet"
                        ],
                        environment: deviceEnvironment
                    )
                    guard installResult.exitCode == 0 else {
                        // Capture devicectl's own words (2026-12-27, eval/device-self-repair-live-20261227):
                        // previously always nil, so an install failure's real cause (confirmed live: e.g. a
                        // free-provisioning app-count limit reached) was invisible to both the retry history
                        // and anyone reading summary.json afterward -- unlike launchFailed, which already
                        // inspects launchResult.output for known patterns just below.
                        let tail = installResult.output.suffix(300)
                        return PhysicalDeviceServiceError.installFailed(tail.isEmpty ? nil : String(tail))
                    }
                    await onStage(.launching)
                    let launchResult = try await run(
                        arguments: [
                            "devicectl", "device", "process", "launch",
                            "--device", device.deviceIdentifier, bundleIdentifier,
                            "--terminate-existing", "--activate", "--quiet"
                        ],
                        environment: deviceEnvironment
                    )
                    guard launchResult.exitCode == 0 else {
                        // Said as it is (2026-11-11: an app that quit at launch was reported as a locked iPhone).
                        let reason = launchResult.output.contains("10004") ? "アプリが起動してすぐに終了しました(起動時の不具合)。"
                            : launchResult.output.lowercased().contains("locked") ? "iPhone がロックされています。" : nil
                        return PhysicalDeviceServiceError.launchFailed(reason)
                    }
                    // devicectl's own exit code only confirms the launch REQUEST was accepted, not that the
                    // process survives (2026-12-27, eval/device-self-repair-live-20261227: confirmed live twice,
                    // an app calling exit(0) and one calling fatalError in its own init both reported this exit
                    // code as 0). Reusing the exact "起動してすぐに終了" phrase the classifier already treats as
                    // stopEarly -- no change to the classifier itself, no new special case.
                    let productName = prepared.configuration.productName
                    let marker = "\(productName).app/\(productName)"
                    let stayedAlive = await launchLivenessChecker.staysAlive {
                        guard let check = try? await run(
                            arguments: ["devicectl", "device", "info", "processes", "--device", device.deviceIdentifier],
                            environment: deviceEnvironment
                        ) else { return false }
                        return check.output.contains(marker)
                    }
                    guard stayedAlive else {
                        return PhysicalDeviceServiceError.launchFailed(
                            "起動してすぐに終了しました(起動後の生存確認で検出)。")
                    }
                    return nil
                } catch {
                    return PhysicalDeviceServiceError.installFailed(String(describing: error))
                }
            },
            reDetectReachable: { [self] _ in
                guard let redetected = try? await deviceInventory.listDevices()
                    .first(where: { $0.deviceIdentifier == device.deviceIdentifier }),
                    redetected.reachability != .unavailable else { return false }
                guard let observation = try? await preparationProvider.inspect(deviceIdentifier: device.deviceIdentifier)
                else { return false }
                return observation.isReady(for: device.deviceIdentifier)
            }
        )
        switch outcome {
        case .success:
            break
        case .gaveUp(let finalError, let history):
            let trail = PhysicalDeviceInstallLaunchRetrier.enrichedDescription(
                finalError: finalError, history: history, maxAttempts: installLaunchRetrier.maxAttempts)
            switch finalError {
            case .launchFailed: throw PhysicalDeviceServiceError.launchFailed(trail)
            default: throw PhysicalDeviceServiceError.installFailed(trail)
            }
        }
        // Its output, kept while it runs, for 「止まった」 later (2026-11-13).
        DeviceConsoleLog.attach(xcrunURL: Self.xcrunURL, projectRoot: rootPath, deviceIdentifier: device.deviceIdentifier,
                                bundleIdentifier: bundleIdentifier, environment: deviceEnvironment)
        failureBudget.recordSuccess(keyPrefix: InstallFailureBudget.keyPrefix(
            appKey: rootPath, deviceIdentifier: device.deviceIdentifier))
        return PhysicalDeviceRunReport(
            deviceName: device.name,
            productName: prepared.configuration.productName,
            bundleIdentifier: bundleIdentifier,
            deviceIdentifier: device.deviceIdentifier,
            profile: profile,
            watchProblem: watchProblem
        )
    }

    // Widened from private (2026-12-27, eval/realistic21-20261227): lets a test call prepare()+signedBuild()
    // directly on a real scaffold with an existing, already-provisioned bundle ID, to verify the signing/build
    // fix (5bfb0e7) end to end without ever reaching install -- nothing outside the module could reach it either
    // way.
    func prepare(rootPath: String, device: PhysicalAppleDevice, derivedDataURL: URL) async throws -> PreparedProject {
        try validateIdentifier(device.destinationIdentifier)
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL.resolvingSymlinksInPath()
        guard let container = locator.locate(rootPath: rootURL.path) else {
            throw PhysicalDeviceServiceError.projectUnavailable
        }
        let environment = try await environment(for: "xcodebuild")
        try await checkXcodeSetup(rootURL: rootURL, environment: environment)
        let listResult = try await run(
            arguments: ["xcodebuild", "-list", "-json"] + container.selectorArguments,
            currentDirectoryURL: rootURL,
            environment: environment
        )
        let schemes = XcodeSchemeParser.schemes(from: listResult.output)
        guard listResult.exitCode == 0,
              let scheme = XcodeProjectSelection.preferredScheme(
                  from: schemes,
                  container: container
              ) else {
            throw PhysicalDeviceServiceError.schemeUnavailable
        }
        let configuration = try await readConfiguration(
            container: container, scheme: scheme, device: device,
            rootURL: rootURL, derivedDataURL: derivedDataURL, environment: environment)
        return PreparedProject(rootURL: rootURL, container: container,
                               configuration: configuration, environment: environment)
    }

    private func readConfiguration(
        container: XcodeProjectContainer, scheme: String, device: PhysicalAppleDevice,
        rootURL: URL, derivedDataURL: URL, environment: [String: String]
    ) async throws -> PhysicalDeviceProjectConfiguration {
        var settingsResult = try await run(
            arguments: buildSettingsArguments(container: container, scheme: scheme,
                                              destinationIdentifier: device.destinationIdentifier,
                                              derivedDataURL: derivedDataURL),
            currentDirectoryURL: rootURL, environment: environment)
        // The settings do not depend on the very iPhone: read again for any iPhone when the named one could not be used
        // just then (2026-11-12: a reinstall right after a fix failed here once and worked a minute later).
        if settingsResult.exitCode != 0 {
            try await Task.sleep(for: .seconds(3))
            settingsResult = try await run(
                arguments: buildSettingsArguments(container: container, scheme: scheme, destinationIdentifier: device.destinationIdentifier,
                                                  derivedDataURL: derivedDataURL)
                    .map { $0 == "id=\(device.destinationIdentifier)" ? "generic/platform=iOS" : $0 },
                currentDirectoryURL: rootURL, environment: environment)
        }
        guard settingsResult.exitCode == 0,
              let configuration = XcodeSigningSettingsParser.configuration(
                  from: settingsResult.output, containerName: container.name, scheme: scheme) else {
            throw PhysicalDeviceServiceError.settingsUnavailable
        }
        return configuration
    }

    private func checkXcodeSetup(rootURL: URL, environment: [String: String]) async throws {
        let result = try await run(
            arguments: ["xcodebuild", "-checkFirstLaunchStatus"],
            currentDirectoryURL: rootURL,
            environment: environment
        )
        guard result.exitCode == 0 else {
            throw PhysicalDeviceServiceError.xcodeUnavailable
        }
    }

}

// Widened from private: read from LocalPhysicalDeviceService+Build.swift's signedBuild(...) too.
struct PreparedProject: Sendable {
    let rootURL: URL
    let container: XcodeProjectContainer
    let configuration: PhysicalDeviceProjectConfiguration
    let environment: [String: String]
}
