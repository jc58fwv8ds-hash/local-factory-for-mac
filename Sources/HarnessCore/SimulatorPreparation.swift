import Foundation

/// What a test needs of the simulator it runs on. `LocalSimulatorService` does it with `simctl`.
protocol TestSimulatorHosting: Sendable {
    func listDevices() async throws -> [SimulatorDevice]
    func createIPhoneDevice() async throws -> SimulatorDevice
    /// True when this call started it, false when it was up already.
    func start(_ device: SimulatorDevice) async throws -> Bool
    /// Returns once an app can be installed on it.
    func waitUntilReady(_ device: SimulatorDevice, limit: Duration) async throws
    func shutDown(_ device: SimulatorDevice) async
}

/// The simulator is made ready as a step of its own, before the test (2026-12-23). Until then `xcodebuild test` started it,
/// and shut it down again when the test was cut off after 3 minutes. The first start after some days of rest took longer
/// than that: the simulator rebuilds its list of apps, and the app to be tested waits for its turn to be installed. So the
/// test was cut off, the half-done rebuild was thrown away with the simulator, and the retry began from nothing again.
/// Here the start has its own limit, and when that runs out the simulator stays up: the next try goes on where this one was.
struct SimulatorPreparation: Sendable {
    let host: any TestSimulatorHosting
    var limit: Duration = .seconds(600)
    var users: SimulatorUsers = .shared

    /// Runs `test` on a simulator that can take an app. One that was started for this is shut down after its last test.
    func run<Result: Sendable>(on device: SimulatorDevice, _ test: () async throws -> Result) async throws -> Result {
        await users.enter(device.id)
        do {
            if try await host.start(device) { await users.startedHere(device.id) }
            try await host.waitUntilReady(device, limit: limit)
        } catch {
            // Stopped by the user: nobody comes back for it. In every other case the next try does.
            await leave(device, shutsDown: Task.isCancelled)
            throw error
        }
        do {
            let result = try await test()
            await leave(device, shutsDown: true)
            return result
        } catch {
            await leave(device, shutsDown: true)
            throw error
        }
    }

    private func leave(_ device: SimulatorDevice, shutsDown: Bool) async {
        guard await users.leave(device.id, shutsDown: shutsDown) else { return }
        // A task of its own: a cancelled one could not run the command.
        await Task.detached { [host] in await host.shutDown(device) }.value
    }
}

/// How many tests use each simulator, and which of them Factory started: one that was up before is never shut down.
actor SimulatorUsers {
    static let shared = SimulatorUsers()
    private var count: [String: Int] = [:]
    private var started: Set<String> = []

    func enter(_ id: String) { count[id, default: 0] += 1 }
    func startedHere(_ id: String) { started.insert(id) }

    /// True when the caller is to shut it down now.
    func leave(_ id: String, shutsDown: Bool) -> Bool {
        count[id, default: 1] -= 1
        guard count[id, default: 0] <= 0 else { return false }
        count[id] = nil
        return shutsDown && started.remove(id) != nil
    }
}
