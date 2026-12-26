import Foundation

/// Low-level Xcode/devicectl command execution, argument building and response parsing, plus the icon/readiness/
/// Watch-reachability checks that read their output. install() (left in LocalAppleAppInstaller.swift) calls into
/// every one of these; none of these calls back into install() itself.
extension LocalAppleAppInstaller {
    func installArguments(device: PhysicalAppleDevice, appURL: URL) -> [String] {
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
    func validateIconAssets(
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

    func iconError(
        _ problem: AppIconProblem,
        app: InstallableAppleApp,
        device: PhysicalAppleDevice
    ) -> AppleAppLibraryError {
        let recorded = failureBudget.recordIconFailure(
            appKey: app.source.rootPath, deviceIdentifier: device.deviceIdentifier, problem: problem)
        return .iconMissing(problem, attempts: recorded.attempts, alreadyStopped: recorded.alreadyStopped)
    }

    /// Why the Watch side will not arrive, or nil when there is no companion or a reachable Watch is present.
    func watchProblem(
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

    func validateReadiness(configuration: AppleAppBuildConfiguration) throws {
        guard configuration.signingStyle == .automatic else {
            throw AppleAppLibraryError.automaticSigningRequired
        }
        // No team check: SigningPreparer writes the keychain's team or repairs it in Xcode's GUI (2026-12-16).
        guard configuration.hasUsableBundleIdentifier else {
            throw AppleAppLibraryError.bundleIdentifierRequired
        }
    }

    func readConfiguration(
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

    func settingsArguments(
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

    func buildArguments(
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

    func builtAppURL(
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

    func verifiedBundleIdentifier(appURL: URL, expected: String?) throws -> String {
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

    func validateIdentifier(_ value: String) throws {
        guard (8...80).contains(value.count),
              value.unicodeScalars.allSatisfy({
                CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).contains($0)
              }) else { throw AppleAppLibraryError.invalidSelection }
    }

    func xcodeEnvironment() async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: "xcodebuild")
        } catch {
            throw AppleAppLibraryError.xcodeUnavailable
        }
    }

    func deviceEnvironment() async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: "devicectl")
        } catch {
            throw AppleAppLibraryError.xcodeUnavailable
        }
    }

    func run(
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
}
