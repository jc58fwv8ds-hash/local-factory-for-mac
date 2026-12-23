import Foundation

public struct LocalSimulatorService: SimulatorProviding, TestSimulatorHosting, Sendable {
    private let environmentResolver = XcodeCommandEnvironmentResolver()
    private let runner = BoundedCommandRunner()
    private static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    private static let maximumScreenshotBytes = 50_000_000

    public init() {}

    public func listDevices() async throws -> [SimulatorDevice] {
        let environment = try await simulatorEnvironment()
        let result = try await run(
            arguments: ["simctl", "list", "devices", "available", "--json"],
            environment: environment
        )
        guard result.exitCode == 0 else {
            throw SimulatorServiceError.serviceUnavailable(summary(of: result.output))
        }
        return SimulatorDeviceParser.devices(from: result.output)
    }

    /// No iPhone simulator exists on this Mac: create one instead of giving up on test verification
    /// (2026-12-12: runtimes were installed but zero devices, so every Xcode test check was unverified).
    public func createIPhoneDevice() async throws -> SimulatorDevice {
        let environment = try await simulatorEnvironment()
        // The JSON listings are ~66 KB each, past the default 40 KB output tail: parsing the tail failed and
        // creation silently never happened (2026-12-12).
        let listing = BoundedCommandRunner(maximumOutputBytes: 300_000)
        func list(_ arguments: [String]) async throws -> BoundedCommandResult {
            try await listing.run(executableURL: Self.xcrunURL, arguments: arguments, environment: environment)
        }
        let runtimes = try await list(["simctl", "list", "runtimes", "--json"])
        let types = try await list(["simctl", "list", "devicetypes", "--json"])
        guard runtimes.exitCode == 0, types.exitCode == 0,
              let runtime = Self.newestIOSRuntime(in: runtimes.output),
              let type = Self.newestIPhoneType(in: types.output) else {
            throw SimulatorServiceError.serviceUnavailable("iPhone Simulatorを作成できませんでした")
        }
        let created = try await run(
            arguments: ["simctl", "create", "Local Factory iPhone", type, runtime],
            environment: environment)
        let id = created.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard created.exitCode == 0, UUID(uuidString: id) != nil else {
            throw SimulatorServiceError.serviceUnavailable(summary(of: created.output))
        }
        let devices = try await listDevices()
        guard let device = devices.first(where: { $0.id == id }) else {
            throw SimulatorServiceError.serviceUnavailable("作成したSimulatorが一覧に出ませんでした")
        }
        return device
    }

    static func newestIOSRuntime(in json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = object["runtimes"] as? [[String: Any]] else { return nil }
        return runtimes
            .filter { ($0["isAvailable"] as? Bool) == true }
            .compactMap { $0["identifier"] as? String }
            .filter { $0.contains(".iOS-") }
            .max { XcodeTestDestinationSelector.runtimeVersion($0)
                .lexicographicallyPrecedes(XcodeTestDestinationSelector.runtimeVersion($1)) }
    }

    static func newestIPhoneType(in json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let types = object["devicetypes"] as? [[String: Any]] else { return nil }
        let iPhones = types.compactMap { entry -> (name: String, id: String)? in
            guard let name = entry["name"] as? String, name.hasPrefix("iPhone"),
                  let id = entry["identifier"] as? String else { return nil }
            return (name, id)
        }
        // The highest model number wins; ties prefer the plain model over Plus/Max/mini variants.
        func rank(_ name: String) -> (Int, Int) {
            let number = name.split(separator: " ").compactMap { Int($0) }.max() ?? 0
            let plain = name.split(separator: " ").count == 2 ? 1 : 0
            return (number, plain)
        }
        return iPhones.max { rank($0.name) < rank($1.name) }?.id
    }

    public func boot(_ device: SimulatorDevice) async throws {
        let identifier = try validatedIdentifier(device.id)
        guard device.state != .booted else { return }
        let environment = try await simulatorEnvironment()
        let bootResult = try await run(
            arguments: ["simctl", "boot", identifier],
            environment: environment
        )
        guard bootResult.exitCode == 0 else {
            throw SimulatorServiceError.serviceUnavailable(summary(of: bootResult.output))
        }
        let statusResult = try await run(
            arguments: ["simctl", "bootstatus", identifier, "-b"],
            environment: environment
        )
        guard statusResult.exitCode == 0 else {
            throw SimulatorServiceError.serviceUnavailable(summary(of: statusResult.output))
        }
    }

    func start(_ device: SimulatorDevice) async throws -> Bool {
        let identifier = try validatedIdentifier(device.id)
        let result = try await run(arguments: ["simctl", "boot", identifier], environment: try await simulatorEnvironment())
        guard result.exitCode != 0 else { return true }
        guard result.output.contains("current state: Boot") else {
            throw SimulatorServiceError.serviceUnavailable(summary(of: result.output))
        }
        return false
    }

    /// `bootstatus` says the start is done while the list of apps is still being rebuilt; `listapps` answers only once it
    /// is, and an app installed meanwhile waits just as long (measured 2026-12-23: 3 s against 58 s).
    func waitUntilReady(_ device: SimulatorDevice, limit: Duration) async throws {
        let identifier = try validatedIdentifier(device.id)
        let environment = try await simulatorEnvironment()
        let end = ContinuousClock.now + limit
        for arguments in [["simctl", "bootstatus", identifier], ["simctl", "listapps", identifier]] {
            let result: BoundedCommandResult
            do {
                result = try await BoundedCommandRunner(timeout: max(.zero, end - .now))
                    .run(executableURL: Self.xcrunURL, arguments: arguments, environment: environment)
            } catch BoundedCommandError.timedOut {
                throw SimulatorServiceError.notReady(minutes: Int(limit.components.seconds / 60))
            }
            guard result.exitCode == 0 else { throw SimulatorServiceError.serviceUnavailable(summary(of: result.output)) }
        }
    }

    func shutDown(_ device: SimulatorDevice) async {
        guard let identifier = try? validatedIdentifier(device.id), let environment = try? await simulatorEnvironment() else { return }
        _ = try? await run(arguments: ["simctl", "shutdown", identifier], environment: environment)
    }

    public func captureScreenshot(of device: SimulatorDevice) async throws -> SimulatorScreenshot {
        guard device.state == .booted else {
            throw SimulatorServiceError.deviceNotBooted
        }
        let identifier = try validatedIdentifier(device.id)
        let environment = try await simulatorEnvironment()
        let imageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("HarnessSimulator-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let result = try await run(
            arguments: ["simctl", "io", identifier, "screenshot", imageURL.path],
            environment: environment
        )
        guard result.exitCode == 0,
              let data = try? Data(contentsOf: imageURL, options: .mappedIfSafe),
              data.count <= Self.maximumScreenshotBytes,
              SimulatorDeviceParser.isPNG(data) else {
            throw SimulatorServiceError.screenshotInvalid
        }
        return SimulatorScreenshot(device: device, pngData: data)
    }

    private func simulatorEnvironment() async throws -> [String: String] {
        do {
            return try await environmentResolver.environment(for: "simctl")
        } catch {
            throw SimulatorServiceError.xcodeUnavailable
        }
    }

    private func run(
        arguments: [String],
        environment: [String: String]
    ) async throws -> BoundedCommandResult {
        do {
            return try await runner.run(
                executableURL: Self.xcrunURL,
                arguments: arguments,
                environment: environment
            )
        } catch BoundedCommandError.unavailable {
            throw SimulatorServiceError.xcodeUnavailable
        } catch BoundedCommandError.timedOut {
            throw SimulatorServiceError.timedOut
        }
    }

    private func validatedIdentifier(_ value: String) throws -> String {
        guard let identifier = UUID(uuidString: value) else {
            throw SimulatorServiceError.invalidDevice
        }
        return identifier.uuidString
    }

    private func summary(of output: String) -> String {
        guard !output.isEmpty else { return "" }
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.suffix(3).joined(separator: " ").prefix(600).description
    }
}
