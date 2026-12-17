import Foundation

struct LocalAppleAppInstaller: Sendable {
    let preparationProvider: any DevicePreparationProviding
    private let signingPreparer: SigningPreparer
    private let failureBudget: InstallFailureBudget
    private let deviceLister: @Sendable () async throws -> [PhysicalAppleDevice]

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
    private let environmentResolver = XcodeCommandEnvironmentResolver()
    private let runner = BoundedCommandRunner(
        timeout: .seconds(180),
        maximumOutputBytes: 2_000_000
    )
    private static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")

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

    private func installArguments(device: PhysicalAppleDevice, appURL: URL) -> [String] {
        ["devicectl", "device", "install", "app", "--device", device.deviceIdentifier, appURL.path, "--quiet"]
    }

    /// Rising with time, in the form CFBundleVersion takes: 261104.2240.
    static func buildNumber(at date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyMMdd.HHmm"
        return format.string(from: date)
    }

    /// The line of devicectl's output that says what went wrong, shortened for the message.
    static func installProblem(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let line = lines.first { $0.localizedCaseInsensitiveContains("error") || $0.contains("エラー") } ?? lines.last
        return line.map { String($0.prefix(200)) }
    }

    /// The project side of the icon guard, for the installing platform and its Watch companion.
    /// The deterministic repair runs first: a designated AppIcon.png already in the project is put
    /// into each app target's catalog (Watch included) and ASSETCATALOG_COMPILER_APPICON_NAME is
    /// written where missing. The guard then re-checks, and only a project the repair could not
    /// fix stops the install (2026-12-16).
    private func validateIconAssets(
        app: InstallableAppleApp,
        configuration: AppleAppBuildConfiguration,
        device: PhysicalAppleDevice,
        rootURL: URL
    ) throws {
        let watch = device.platform == .iPhone ? app.configuration(for: .appleWatch) : nil
        let mainProblem = AppIconInstallGuard.projectProblem(
            rootURL: rootURL, appIconName: configuration.appIconName)
        let watchProblem = watch.flatMap {
            $0.appIconName != configuration.appIconName
                ? AppIconInstallGuard.projectProblem(rootURL: rootURL, appIconName: $0.appIconName)
                : nil
        }
        let repaired = AppIconProjectRepairer.repair(
            rootURL: rootURL,
            containerURL: rootURL.appendingPathComponent(app.container.relativePath, isDirectory: true),
            appIconNames: [configuration.appIconName, watch?.appIconName])
        func effectiveName(_ name: String?) -> String? {
            (name?.isEmpty == false) ? name : (repaired ? "AppIcon" : nil)
        }
        if mainProblem != nil,
           let remaining = AppIconInstallGuard.projectProblem(
               rootURL: rootURL, appIconName: effectiveName(configuration.appIconName)) {
            throw iconError(remaining, app: app, device: device)
        }
        if let watch, watchProblem != nil,
           let remaining = AppIconInstallGuard.projectProblem(
               rootURL: rootURL, appIconName: effectiveName(watch.appIconName)) {
            throw iconError(remaining, app: app, device: device)
        }
    }

    private func iconError(
        _ problem: AppIconProblem,
        app: InstallableAppleApp,
        device: PhysicalAppleDevice
    ) -> AppleAppLibraryError {
        let recorded = failureBudget.recordIconFailure(
            appKey: app.source.rootPath, deviceIdentifier: device.deviceIdentifier, problem: problem)
        return .iconMissing(problem, attempts: recorded.attempts, alreadyStopped: recorded.alreadyStopped)
    }

    /// Why the Watch side will not arrive, or nil when there is no companion or a reachable Watch is present.
    private func watchProblem(
        app: InstallableAppleApp,
        device: PhysicalAppleDevice,
        appURL: URL
    ) async -> String? {
        guard device.platform == .iPhone else { return nil }
        let embedded = AppIconInstallGuard.embeddedWatchApps(appURL: appURL)
        let hasCompanion = app.configuration(for: .appleWatch) != nil || !embedded.isEmpty
        guard hasCompanion else { return nil }
        if app.configuration(for: .appleWatch) != nil, embedded.isEmpty {
            return "Watchコンパニオンがビルド成果物に含まれていないため、Apple Watch側は届きません。"
        }
        do {
            let devices = try await deviceLister()
            return WatchInstallReachability.problem(hasWatchCompanion: true, devices: devices)
        } catch {
            return "Apple Watchへの到達性をdevicectlで確認できませんでした(\(error.localizedDescription))。"
        }
    }

    private func validateReadiness(configuration: AppleAppBuildConfiguration) throws {
        guard configuration.signingStyle == .automatic else {
            throw AppleAppLibraryError.automaticSigningRequired
        }
        // No team check: SigningPreparer writes the keychain's team or repairs it in Xcode's GUI (2026-12-16).
        guard configuration.hasUsableBundleIdentifier else {
            throw AppleAppLibraryError.bundleIdentifierRequired
        }
    }

    private func readConfiguration(
        app: InstallableAppleApp,
        selected: AppleAppBuildConfiguration,
        device: PhysicalAppleDevice,
        rootURL: URL,
        derivedDataURL: URL,
        environment: [String: String]
    ) async throws -> AppleAppBuildConfiguration {
        let settings = try await run(
            settingsArguments(app: app, configuration: selected, device: device, derivedDataURL: derivedDataURL),
            rootURL: rootURL,
            environment: environment
        )
        // xcodebuild waits for a locked iPhone and then gives up on the destination (2026-10-18): say so plainly.
        if settings.exitCode != 0, settings.output.contains("needs to be unlocked") {
            throw AppleAppLibraryError.deviceLocked
        }
        guard settings.exitCode == 0,
              let current = AppleAppBuildSettingsParser.configuration(
                from: settings.output,
                requestedPlatform: device.platform,
                scheme: selected.scheme
              ) else {
            throw AppleAppLibraryError.settingsUnavailable
        }
        return current
    }

    private func settingsArguments(
        app: InstallableAppleApp,
        configuration: AppleAppBuildConfiguration,
        device: PhysicalAppleDevice,
        derivedDataURL: URL
    ) -> [String] {
        ["xcodebuild"] + app.container.selectorArguments + [
            "-scheme", configuration.scheme,
            "-configuration", "Debug",
            "-sdk", device.platform == .iPhone ? "iphoneos" : "watchos",
            "-destination", "id=\(device.destinationIdentifier)",
            "-derivedDataPath", derivedDataURL.path,
            "-showBuildSettings", "-json"
        ]
    }

    private func buildArguments(
        app: InstallableAppleApp,
        configuration: AppleAppBuildConfiguration,
        device: PhysicalAppleDevice,
        derivedDataURL: URL
    ) -> [String] {
        ["xcodebuild"] + app.container.selectorArguments + [
            "-scheme", configuration.scheme,
            "-configuration", "Debug",
            "-destination", "id=\(device.destinationIdentifier)",
            "-derivedDataPath", derivedDataURL.path,
            "-allowProvisioningUpdates",
            "-allowProvisioningDeviceRegistration",
            "-hideShellScriptEnvironment",
            // A new number for every install (2026-11-04: both apps stayed at build 1, and the iPhone's Watch app left the old
            // Watch app in place). The iPhone app and the Watch app inside it get the same one, as watchOS requires.
            "CURRENT_PROJECT_VERSION=\(Self.buildNumber())",
            "build"
        ]
    }

    private func builtAppURL(
        configuration: AppleAppBuildConfiguration,
        derivedDataURL: URL
    ) throws -> URL {
        guard let directory = configuration.targetBuildDirectory,
              let product = configuration.fullProductName,
              product.hasSuffix(".app") else {
            throw AppleAppLibraryError.appProductUnavailable
        }
        let root = derivedDataURL.standardizedFileURL.resolvingSymlinksInPath()
        let appURL = URL(fileURLWithPath: directory, isDirectory: true)
            .appendingPathComponent(product, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard appURL.path.hasPrefix(root.path + "/"),
              FileManager.default.fileExists(atPath: appURL.path) else {
            throw AppleAppLibraryError.appProductUnavailable
        }
        return appURL
    }

    private func verifiedBundleIdentifier(appURL: URL, expected: String?) throws -> String {
        let infoURL = appURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              data.count <= 1_000_000,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let values = plist as? [String: Any],
              let identifier = values["CFBundleIdentifier"] as? String,
              identifier == expected,
              identifier.count <= 255 else {
            throw AppleAppLibraryError.appProductUnavailable
        }
        return identifier
    }

    private func validateIdentifier(_ value: String) throws {
        guard (8...80).contains(value.count),
              value.unicodeScalars.allSatisfy({
                CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).contains($0)
              }) else { throw AppleAppLibraryError.invalidSelection }
    }

    private func xcodeEnvironment() async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: "xcodebuild")
        } catch {
            throw AppleAppLibraryError.xcodeUnavailable
        }
    }

    private func deviceEnvironment() async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: "devicectl")
        } catch {
            throw AppleAppLibraryError.xcodeUnavailable
        }
    }

    private func run(
        _ arguments: [String],
        rootURL: URL?,
        environment: [String: String]
    ) async throws -> BoundedCommandResult {
        do {
            return try await runner.run(
                executableURL: Self.xcrunURL,
                arguments: arguments,
                currentDirectoryURL: rootURL,
                environment: environment
            )
        } catch BoundedCommandError.timedOut {
            throw AppleAppLibraryError.timedOut
        } catch {
            throw AppleAppLibraryError.xcodeUnavailable
        }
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
