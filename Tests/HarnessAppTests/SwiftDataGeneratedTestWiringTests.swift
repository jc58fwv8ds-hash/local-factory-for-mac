import Foundation
import Testing
import HarnessCore
@testable import HarnessApp

/// 2026-12-26 (監督 instruction「起点配線」): `SwiftDataGeneratedTestWiring.attempt(rootPath:support:)` is the
/// function `ProjectValidationSession.start(onComplete:)` now calls right before `provider.validate(rootPath:)` —
/// these tests exercise it directly, the same shape the real pipeline would present it (a project root with the
/// Local Factory template's own `{productName}`/`{productName}Tests` folder convention).
@Suite struct SwiftDataGeneratedTestWiringTests {
    private static let modelSource = """
    @Model
    final class Plant {
        var name: String
        var note: String = ""
    }
    final class Store {
        var plants: [Plant] { [] }
        func add(name: String) { let plant = Plant(); _ = plant }
        func updateNote(plant: Plant, note: String) { plant.note = note }
    }
    """

    private func project() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataWiringTest-\(UUID().uuidString)")
        let app = root.appendingPathComponent("App")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Self.modelSource.write(to: app.appendingPathComponent("Plant.swift"), atomically: true, encoding: .utf8)
        return root
    }

    @Test func aRealXcodeProjectWithAModelGetsTheGeneratedTestInstalled() throws {
        let root = try project()
        defer { try? FileManager.default.removeItem(at: root) }
        SwiftDataGeneratedTestWiring.attempt(
            rootPath: root.path, support: ProjectValidationSupport(system: .xcode, containerName: "App.xcodeproj")
        )
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("AppTests/GeneratedRoundTripTests.swift").path))
    }

    @Test func aSwiftPackageProjectIsLeftAlone() throws {
        let root = try project()
        defer { try? FileManager.default.removeItem(at: root) }
        SwiftDataGeneratedTestWiring.attempt(rootPath: root.path, support: ProjectValidationSupport(system: .swiftPackage))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("AppTests").path))
    }

    @Test func unknownSupportIsLeftAlone() throws {
        let root = try project()
        defer { try? FileManager.default.removeItem(at: root) }
        SwiftDataGeneratedTestWiring.attempt(rootPath: root.path, support: nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("AppTests").path))
    }

    @Test func aProjectWithNoModelAtAllIsLeftAlone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataWiringTest-\(UUID().uuidString)")
        let app = root.appendingPathComponent("App")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try "struct ContentView {}\n".write(to: app.appendingPathComponent("ContentView.swift"), atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        SwiftDataGeneratedTestWiring.attempt(
            rootPath: root.path, support: ProjectValidationSupport(system: .xcode, containerName: "App.xcodeproj")
        )
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("AppTests").path))
    }

    /// A real, user-authored test file with the generator's exact target filename is never overwritten by the
    /// wiring either — the same guard `installIfSafe` already has, exercised through the real call path.
    @Test func existingUserTestsWithTheSameNameAreNeverOverwrittenThroughTheWiring() throws {
        let root = try project()
        defer { try? FileManager.default.removeItem(at: root) }
        let testsFolder = root.appendingPathComponent("AppTests")
        try FileManager.default.createDirectory(at: testsFolder, withIntermediateDirectories: true)
        let userOwn = "// hand-written\n@Test func myOwnTest() {}\n"
        try userOwn.write(to: testsFolder.appendingPathComponent("GeneratedRoundTripTests.swift"), atomically: true, encoding: .utf8)
        SwiftDataGeneratedTestWiring.attempt(
            rootPath: root.path, support: ProjectValidationSupport(system: .xcode, containerName: "App.xcodeproj")
        )
        let unchanged = try String(contentsOf: testsFolder.appendingPathComponent("GeneratedRoundTripTests.swift"), encoding: .utf8)
        #expect(unchanged == userOwn)
    }
}
