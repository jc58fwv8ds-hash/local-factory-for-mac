import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-23: the first start of the simulator after five days took longer than a test may. `xcodebuild` was cut off after
/// 3 minutes and took the simulator down with it, so the retry began from nothing and was cut off as well.
@Suite struct SimulatorPreparationTests {
    private let device = SimulatorDevice(id: UUID().uuidString, name: "iPhone 18 Pro", runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-27-0",
                                         runtimeName: "iOS 27.0", state: .shutdown)

    /// The check's own test step, with a simulator and an `xcodebuild` that behave as measured.
    private func check(_ simulator: FakeSimulator, room: MemoryRoom = MemoryRoom(read: { nil })) async throws -> ProjectValidationCheck {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("simulator-preparation-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await XcodeProjectValidationService(runner: FakeXcodebuild(simulator: simulator), simulators: simulator, room: room).testCheck(
            rootURL: folder, container: XcodeProjectContainer(kind: .project, relativePath: "App.xcodeproj"), scheme: "App",
            derivedDataURL: folder, environment: [:])
    }

    @Test func aSlowFirstStartIsWaitedForBeforeTheTest() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 4)
        #expect(try await check(simulator).succeeded)
        #expect(await simulator.log == ["start", "ready", "test", "off"])
    }

    @Test func aStartThatRunsOutOfTimeGoesOnInTheNextTry() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 14)
        await #expect(throws: SimulatorServiceError.notReady(minutes: 10)) { try await check(simulator) }
        #expect(await simulator.isUp)
        #expect(try await check(simulator).succeeded)
        #expect(await simulator.log == ["start", "not ready", "ready", "test", "off"])
    }

    @Test func aSimulatorThatWasUpStaysUp() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 0, isUp: true)
        #expect(try await check(simulator).succeeded)
        #expect(await simulator.log == ["ready", "test"])
    }

    @Test func aTestThatIsCutOffTakesTheSimulatorDown() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 0, testHangs: true)
        await #expect(throws: ProjectValidationError.timedOut(.xcodeTest)) { try await check(simulator) }
        #expect(await simulator.log == ["start", "ready", "test", "off"])
    }

    @Test func theLastOfTwoTestsShutsItDown() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 0), preparation = SimulatorPreparation(host: simulator, users: SimulatorUsers())
        try await preparation.run(on: device) {
            try await preparation.run(on: device) {}
            #expect(await simulator.isUp)
        }
        #expect(await simulator.log == ["start", "ready", "ready", "off"])
    }

    @Test func stoppedByTheUserItIsShutDown() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 4, waitsForReal: true)
        let run = Task { try await SimulatorPreparation(host: simulator, users: SimulatorUsers()).run(on: device) {} }
        while await simulator.log != ["start"] { try await Task.sleep(for: .milliseconds(5)) }
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await simulator.log == ["start", "off"])
    }

    /// The model has just answered and still holds the memory: neither the simulator nor the test starts before there is room.
    @Test func theModelMakesRoomFirst() async throws {
        let simulator = FakeSimulator(device, minutesToReady: 0), memory = FakeMemory(gigabytes: 32, lockedFor: 3)
        let done = try await check(simulator, room: MemoryRoom(step: .milliseconds(1)) {
            #expect(await simulator.log.isEmpty)
            return await memory.read()
        })
        #expect(done.succeeded)
        #expect(await memory.readings == 4)
        #expect(await simulator.log == ["start", "ready", "test", "off"])
        #expect(done.output.contains("モデルがメモリを空けるのを"))
        #expect(try await !check(FakeSimulator(device, minutesToReady: 0)).output.contains("モデルが"))
    }

    @Test func theReasonSaysThatItGoesOn() {
        #expect(SimulatorServiceError.notReady(minutes: 10).localizedDescription.contains("続きから準備します"))
    }

    /// The real thing: a new app, as AUTOPILOT makes it, built and tested on this Mac's simulator (about a minute).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_XCODE_TESTS"] == "1"))
    func aNewAppIsBuiltAndTestedOnTheRealSimulator() async throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("simulator-preparation-app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let app = try AppleAppScaffolder().create(.init(parentDirectoryPath: parent.path, productName: "SimulatorProbe",
                                                        displayName: "Simulator Probe"))
        let report = try await XcodeProjectValidationService().validate(rootPath: app.rootPath)
        #expect(report.checks.map(\.kind) == [.xcodeBuild, .xcodeTest])
        for check in report.checks { #expect(check.succeeded, "\(check.kind): \(check.output.suffix(1500))") }

        // Nobody is left behind who refuses the next build of this Mac, such as the user's own in Xcode. That one writes where
        // the check may not: not into the temporary folder.
        let outside = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(parent.lastPathComponent)
        defer { try? FileManager.default.removeItem(at: outside) }
        let build = try await ValidationCommandRunner().run(
            kind: .xcodeBuild, executableURL: URL(fileURLWithPath: "/usr/bin/xcodebuild"),
            arguments: ["build", "-project", "SimulatorProbe.xcodeproj", "-scheme", "SimulatorProbe", "-derivedDataPath", outside.path,
                        "-destination", "generic/platform=iOS Simulator", "CODE_SIGNING_ALLOWED=NO"],
            currentDirectoryURL: URL(fileURLWithPath: app.rootPath), environment: ProcessInfo.processInfo.environment)
        #expect(build.exitCode == 0, "\(build.output.suffix(1500))")
    }
}

/// All but 2 GB are locked for so many readings, then only what the system itself needs.
private actor FakeMemory {
    private(set) var readings = 0
    private let physical: UInt64, lockedFor: Int
    init(gigabytes: UInt64, lockedFor: Int) { physical = gigabytes << 30; self.lockedFor = lockedFor }

    func read() -> MemoryRoom.Reading {
        readings += 1
        return .init(physical: physical, locked: readings <= lockedFor ? physical - 2 << 30 : 3 << 30)
    }
}

/// Off, it forgets how far it had come.
private actor FakeSimulator: TestSimulatorHosting {
    private(set) var log: [String] = []
    private(set) var isUp: Bool
    private let device: SimulatorDevice, needed: Int, testHangs: Bool, waitsForReal: Bool
    private var done = 0

    init(_ device: SimulatorDevice, minutesToReady: Int, isUp: Bool = false, testHangs: Bool = false, waitsForReal: Bool = false) {
        self.device = device; needed = minutesToReady; self.isUp = isUp; self.testHangs = testHangs; self.waitsForReal = waitsForReal
    }

    func listDevices() -> [SimulatorDevice] {
        [SimulatorDevice(id: device.id, name: device.name, runtimeIdentifier: device.runtimeIdentifier, runtimeName: device.runtimeName,
                         state: isUp ? .booted : .shutdown)]
    }
    func createIPhoneDevice() throws -> SimulatorDevice { throw SimulatorServiceError.invalidDevice }

    func start(_ device: SimulatorDevice) -> Bool {
        guard !isUp else { return false }
        isUp = true; done = 0; log.append("start")
        return true
    }

    func waitUntilReady(_ device: SimulatorDevice, limit: Duration) async throws {
        if waitsForReal { try await Task.sleep(for: .seconds(60)) }
        let minutes = Int(limit.components.seconds / 60)
        done += min(minutes, needed - done)
        guard done >= needed else { log.append("not ready"); throw SimulatorServiceError.notReady(minutes: minutes) }
        log.append("ready")
    }

    func shutDown(_ device: SimulatorDevice) { isUp = false; done = 0; log.append("off") }

    /// `xcodebuild test`: 3 minutes in all, and a simulator it had to start goes down with it.
    func test() throws -> ValidationCommandResult {
        let wasUp = isUp
        log.append("test")
        if !wasUp { done = 0 }
        guard !testHangs, done + 3 > needed else { if !wasUp { isUp = false; done = 0 }; throw ProjectValidationError.timedOut(.xcodeTest) }
        return ValidationCommandResult(exitCode: 0, output: "** TEST SUCCEEDED **", outputWasTruncated: false, duration: 5)
    }
}

private struct FakeXcodebuild: ValidationCommandRunning {
    let simulator: FakeSimulator
    func run(kind: ProjectValidationKind, executableURL: URL, arguments: [String], currentDirectoryURL: URL?,
             environment: [String: String]) async throws -> ValidationCommandResult { try await simulator.test() }
}
