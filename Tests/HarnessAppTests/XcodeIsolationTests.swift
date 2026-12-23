import Foundation
import Testing
@testable import HarnessCore

/// 2026-10-12 review: Xcode projects were built and tested without the OS sandbox. Now build and test run inside one
/// with no network and writes only to the run's folder and macOS's per-user temporary and cache folders.
struct XcodeIsolationTests {
    @Test func theProfileBlocksTheNetworkAndConfinesWrites() {
        let work = URL(fileURLWithPath: "/tmp/HarnessDerivedData-x")
        let profile = XcodeIsolation.profile(workDirectory: work)
        #expect(profile.contains("(deny network*)") && profile.contains("(deny file-write*)"))
        #expect(profile.contains("(subpath \"/private/tmp/HarnessDerivedData-x\")"))   // the real path, not the /tmp link
        #expect(profile.contains("/private/var/folders/"))
        // The one deliberate, narrow exception under the real home directory: Xcode's package graph loading writes
        // SwiftPM's compiled-manifest cache here with no redirect flag, even with dependencies already cloned and
        // -disableAutomaticPackageResolution set (2026-12-09). Nothing else under /Users is ever allowed.
        let swiftPMManifestCache = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/org.swift.swiftpm").path
        #expect(profile.contains("(subpath \"\(swiftPMManifestCache)\")"))
        let withoutSwiftPMCache = profile.replacingOccurrences(
            of: "(subpath \"\(swiftPMManifestCache)\")",
            with: ""
        )
        #expect(!withoutSwiftPMCache.contains("(subpath \"/Users"))
    }

    @Test func profileAllowsWritingTheSwiftPMManifestCache() {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("XcodeIsolation-\(UUID())")
        let profile = XcodeIsolation.profile(workDirectory: work)

        #expect(profile.contains("org.swift.swiftpm"))
    }

    /// 2026-12-23: a helper of `actool` born in here outlived the check and refused every other build of the Mac.
    @Test func theAssetCompilerLeavesNoHelperBehind() {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("XcodeIsolation-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let environment = XcodeProjectValidationService().isolatedEnvironment(["PATH": "/usr/bin"], derivedDataURL: work)
        #expect(environment["IBToolNeverDeque"] == "1")
        #expect(environment["PATH"] == "/usr/bin")
        #expect(environment["TMPDIR"] == work.path + "/tmp/")
    }

    @Test func aSandboxedCommandCannotWriteOutsideOrReachTheNetwork() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-isolation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        func run(_ arguments: [String]) -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            process.arguments = ["-p", XcodeIsolation.profile(workDirectory: work)] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run(); process.waitUntilExit()
            return process.terminationStatus
        }
        let outside = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("harness-isolation-\(UUID().uuidString)")
        #expect(run(["/usr/bin/touch", outside.path]) != 0)
        #expect(!FileManager.default.fileExists(atPath: outside.path))
        #expect(run(["/usr/bin/touch", work.appendingPathComponent("inside").path]) == 0)
        #expect(run(["/usr/bin/curl", "-s", "-m", "5", "-o", "/dev/null", "https://example.com"]) != 0)
    }

    /// The real verification of the repository's iPhone app, build and Simulator tests inside the sandbox (about a minute).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_XCODE_TESTS"] == "1"))
    func harnessRemoteBuildsAndTestsInsideTheSandbox() async throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("HarnessRemote")
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-isolation-app-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: source, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let report = try await XcodeProjectValidationService().validate(rootPath: copy.path)
        for check in report.checks { #expect(check.succeeded, "\(check.kind): \(check.output.suffix(1500))") }
        #expect(report.checks.first?.output.contains("隔離(通信なし)") == true)
    }
}
