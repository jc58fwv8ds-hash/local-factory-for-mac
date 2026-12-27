import Foundation

/// Low-level Xcode command execution and response parsing: running `xcrun xcodebuild`/`devicectl`, parsing their
/// output, and the small checks (identifiers, the built .app's bundle id) that read it. `inspect`/`run(rootPath:
/// device:onStage:)`/`prepare`/`readConfiguration` (the higher-level prepare/sign/build/install orchestration,
/// left in LocalPhysicalDeviceService.swift) call into every one of these; none of these calls back into them.
extension LocalPhysicalDeviceService {
    /// Bounded, classified retry around the plain build command only (2026-12-27, eval/realistic21-20261227):
    /// the one-shot GUI signing repair (run by the caller before this) never runs twice in one install --
    /// only the xcodebuild invocation that follows it gets retried here, and only for reasons
    /// `PhysicalDeviceFailureClassifier` calls retryable (provisioningFailed/destinationUnavailable: a
    /// profile-propagation delay or a transient device hiccup are both plausible). Every other reason,
    /// including a signing-repair problem already known before the first attempt, stops immediately with its
    /// own guidance intact.
    func signedBuild(prepared: PreparedProject, device: PhysicalAppleDevice, signing: SigningPreparation,
                      derivedDataURL: URL, preflight: ProvisioningProfilePreflight.Summary) async throws {
        let outcome = await installLaunchRetrier.run(
            attempt: { [self] _ in
                guard let buildResult = try? await run(
                    arguments: signedBuildArguments(
                        container: prepared.container, scheme: prepared.configuration.scheme,
                        destinationIdentifier: device.destinationIdentifier,
                        derivedDataURL: derivedDataURL, team: signing.teamForBuild
                    ),
                    currentDirectoryURL: prepared.rootURL, environment: prepared.environment
                ) else { return .buildFailed(.generic) }
                guard buildResult.exitCode != 0 else { return nil }
                if let problem = signing.repairProblem { return .signingSetupFailed(problem) }
                let reason = PhysicalDeviceBuildFailureClassifier.classify(buildResult.output)
                var rawLog = String(buildResult.output.suffix(1500))
                rawLog = rawLog.split(separator: "\n").filter { !$0.lowercased().contains("password") }
                    .joined(separator: "\n")
                if PhysicalDeviceFailureClassifier.accountLimitLikely(rawLog: rawLog) {
                    rawLog = "[アカウント側の上限の可能性あり] " + rawLog
                }
                // The preflight note is computed before this build ran at all (LocalPhysicalDeviceService.run),
                // from local profile-cache state only -- attached here, at the point a provisioning failure
                // actually occurs, so it reaches the same evidence surface (rawLog -> summary.json) a human or
                // the CLI already reads, without inventing a second reporting channel.
                if reason == .provisioningFailed, let note = preflight.note {
                    rawLog = "[事前診断] " + note + " / " + rawLog
                }
                return .buildFailed(reason, rawLog: rawLog)
            },
            reDetectReachable: { [self] _ in
                (try? await deviceInventory.listDevices())?
                    .first(where: { $0.deviceIdentifier == device.deviceIdentifier })?
                    .reachability != .unavailable
            }
        )
        guard case .gaveUp(let finalError, let history) = outcome else { return }
        signing.retirement?.restore()
        if case .signingSetupFailed = finalError { throw finalError }
        let trail = PhysicalDeviceInstallLaunchRetrier.enrichedDescription(
            finalError: finalError, history: history, maxAttempts: installLaunchRetrier.maxAttempts)
        if case .buildFailed(let reason, let rawLog) = finalError {
            throw PhysicalDeviceServiceError.buildFailed(
                reason, rawLog: [rawLog, trail].compactMap { $0 }.joined(separator: " / "))
        }
        throw finalError
    }

    func iconError(
        _ problem: AppIconProblem,
        rootPath: String,
        device: PhysicalAppleDevice
    ) -> PhysicalDeviceServiceError {
        let recorded = failureBudget.recordIconFailure(
            appKey: rootPath, deviceIdentifier: device.deviceIdentifier, problem: problem)
        return .iconMissing(problem, attempts: recorded.attempts, alreadyStopped: recorded.alreadyStopped)
    }

    func watchProblem(appURL: URL) async -> String? {
        guard !AppIconInstallGuard.embeddedWatchApps(appURL: appURL).isEmpty else { return nil }
        do {
            let devices = try await deviceInventory.listDevices()
            return WatchInstallReachability.problem(hasWatchCompanion: true, devices: devices)
        } catch {
            return "Apple Watchへの到達性をdevicectlで確認できませんでした(\(error.localizedDescription))。"
        }
    }

    func environment(for tool: String) async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: tool)
        } catch {
            throw PhysicalDeviceServiceError.xcodeUnavailable
        }
    }

    func run(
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

    func buildSettingsArguments(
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

    func signedBuildArguments(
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

    func builtAppURL(configuration: PhysicalDeviceProjectConfiguration, derivedDataURL: URL) throws -> URL {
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

    func bundleIdentifier(appURL: URL, expected: String?) throws -> String {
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

    func validateIdentifier(_ value: String) throws {
        guard (8...80).contains(value.count),
              value.unicodeScalars.allSatisfy({
                  CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).contains($0)
              }) else {
            throw PhysicalDeviceServiceError.invalidDevice
        }
    }

    func temporaryDerivedDataURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("HarnessDeviceBuild-\(UUID().uuidString)", isDirectory: true)
    }
}
