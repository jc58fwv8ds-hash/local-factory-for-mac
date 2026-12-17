import Foundation

public struct LocalPhysicalDeviceService: PhysicalDeviceProviding, Sendable {
    private let locator = XcodeProjectLocator()
    private let environmentResolver = XcodeCommandEnvironmentResolver()
    private let deviceInventory = LocalAppleDeviceInventoryService()
    private let preparationProvider: any DevicePreparationProviding
    private let signingPreparer: SigningPreparer
    private let failureBudget: InstallFailureBudget
    private let runner = BoundedCommandRunner(timeout: .seconds(180), maximumOutputBytes: 2_000_000)
    private static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")

    public init(preparationProvider: any DevicePreparationProviding = LocalDevicePreparationService(),
                signingRepairer: (any SigningRepairing)? = nil,
                failureBudget: InstallFailureBudget = .shared) {
        self.preparationProvider = preparationProvider
        self.signingPreparer = SigningPreparer(repairer: signingRepairer)
        self.failureBudget = failureBudget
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
        let buildResult = try await run(
            arguments: signedBuildArguments(
                container: prepared.container,
                scheme: prepared.configuration.scheme,
                destinationIdentifier: device.destinationIdentifier,
                derivedDataURL: derivedDataURL,
                team: signing.teamForBuild
            ),
            currentDirectoryURL: prepared.rootURL,
            environment: prepared.environment
        )
        guard buildResult.exitCode == 0 else {
            signing.retirement?.restore()
            if let problem = signing.repairProblem {
                throw PhysicalDeviceServiceError.signingSetupFailed(problem)
            }
            throw PhysicalDeviceServiceError.buildFailed(
                PhysicalDeviceBuildFailureClassifier.classify(buildResult.output)
            )
        }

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

        await onStage(.installing)
        let installResult = try await run(
            arguments: [
                "devicectl", "device", "install", "app",
                "--device", device.deviceIdentifier, appURL.path, "--quiet"
            ],
            environment: deviceEnvironment
        )
        guard installResult.exitCode == 0 else {
            throw PhysicalDeviceServiceError.installFailed()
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
            throw PhysicalDeviceServiceError.launchFailed(reason)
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

    private func iconError(
        _ problem: AppIconProblem,
        rootPath: String,
        device: PhysicalAppleDevice
    ) -> PhysicalDeviceServiceError {
        let recorded = failureBudget.recordIconFailure(
            appKey: rootPath, deviceIdentifier: device.deviceIdentifier, problem: problem)
        return .iconMissing(problem, attempts: recorded.attempts, alreadyStopped: recorded.alreadyStopped)
    }

    private func watchProblem(appURL: URL) async -> String? {
        guard !AppIconInstallGuard.embeddedWatchApps(appURL: appURL).isEmpty else { return nil }
        do {
            let devices = try await deviceInventory.listDevices()
            return WatchInstallReachability.problem(hasWatchCompanion: true, devices: devices)
        } catch {
            return "Apple Watchへの到達性をdevicectlで確認できませんでした(\(error.localizedDescription))。"
        }
    }

    private func prepare(rootPath: String, device: PhysicalAppleDevice, derivedDataURL: URL) async throws -> PreparedProject {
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

    private func environment(for tool: String) async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: tool)
        } catch {
            throw PhysicalDeviceServiceError.xcodeUnavailable
        }
    }

    private func run(
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]
    ) async throws -> BoundedCommandResult {
        do {
            return try await runner.run(
                executableURL: Self.xcrunURL,
                arguments: arguments,
                currentDirectoryURL: currentDirectoryURL,
                environment: environment
            )
        } catch BoundedCommandError.timedOut {
            throw PhysicalDeviceServiceError.timedOut
        } catch {
            throw PhysicalDeviceServiceError.xcodeUnavailable
        }
    }

    private func buildSettingsArguments(
        container: XcodeProjectContainer,
        scheme: String,
        destinationIdentifier: String,
        derivedDataURL: URL,
        team: String? = nil
    ) -> [String] {
        // The Mac's own team when the project names none, for this build only (2026-11-10).
        let teamSetting = team.map { ["DEVELOPMENT_TEAM=\($0)"] } ?? []
        return ["xcodebuild"] + container.selectorArguments + teamSetting + [
            "-scheme", scheme, "-configuration", "Debug", "-sdk", "iphoneos",
            "-destination", "id=\(destinationIdentifier)", "-derivedDataPath", derivedDataURL.path,
            "-showBuildSettings", "-json"
        ]
    }

    private func signedBuildArguments(
        container: XcodeProjectContainer,
        scheme: String,
        destinationIdentifier: String,
        derivedDataURL: URL,
        team: String? = nil
    ) -> [String] {
        // The Mac's own team when the project names none, for this build only (2026-11-10).
        let teamSetting = team.map { ["DEVELOPMENT_TEAM=\($0)"] } ?? []
        return ["xcodebuild"] + container.selectorArguments + teamSetting + [
            "-scheme", scheme, "-configuration", "Debug",
            "-destination", "id=\(destinationIdentifier)", "-derivedDataPath", derivedDataURL.path,
            "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration",
            "-hideShellScriptEnvironment", "build"
        ]
    }

    private func builtAppURL(configuration: PhysicalDeviceProjectConfiguration, derivedDataURL: URL) throws -> URL {
        guard let directory = configuration.targetBuildDirectory,
              let product = configuration.fullProductName,
              product.hasSuffix(".app") else {
            throw PhysicalDeviceServiceError.appProductUnavailable
        }
        let root = derivedDataURL.standardizedFileURL.resolvingSymlinksInPath()
        let appURL = URL(fileURLWithPath: directory, isDirectory: true)
            .appendingPathComponent(product, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        guard appURL.path.hasPrefix(root.path + "/"),
              FileManager.default.fileExists(atPath: appURL.path) else {
            throw PhysicalDeviceServiceError.appProductUnavailable
        }
        return appURL
    }

    private func bundleIdentifier(appURL: URL, expected: String?) throws -> String {
        let infoURL = appURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              data.count <= 1_000_000,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let values = plist as? [String: Any],
              let identifier = values["CFBundleIdentifier"] as? String,
              identifier == expected,
              identifier.count <= 255 else {
            throw PhysicalDeviceServiceError.appProductUnavailable
        }
        return identifier
    }

    private func validateIdentifier(_ value: String) throws {
        guard (8...80).contains(value.count),
              value.unicodeScalars.allSatisfy({
                  CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).contains($0)
              }) else {
            throw PhysicalDeviceServiceError.invalidDevice
        }
    }

    private func temporaryDerivedDataURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("HarnessDeviceBuild-\(UUID().uuidString)", isDirectory: true)
    }
}

private struct PreparedProject: Sendable {
    let rootURL: URL
    let container: XcodeProjectContainer
    let configuration: PhysicalDeviceProjectConfiguration
    let environment: [String: String]
}
