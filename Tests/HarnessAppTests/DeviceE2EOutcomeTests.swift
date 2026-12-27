import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-28, chappy実コード監査 P0: NewAppDeviceE2EChecks.swift's false-success path (no device / not
/// ready silently returning as a pass, a real install/launch failure being printed and swallowed instead of
/// thrown, a claimed "project kept" path that the function's own `defer` had already removed). These two types
/// carry the fixed behavior; none of this needs a real device to verify.
struct DeviceE2EOutcomeTests {
    @Test func theWordPASSNeverAppearsOutsideThePassedCase() {
        #expect(DeviceE2EOutcome.inconclusive(reason: "no device").summaryLine.contains("PASS") == false)
        #expect(DeviceE2EOutcome.failed(reason: "install failed").summaryLine.contains("PASS") == false)
        #expect(DeviceE2EOutcome.passed(detail: "ok").summaryLine.contains("PASS"))
    }

    @Test func eachCaseIsLabeledUnambiguously() {
        #expect(DeviceE2EOutcome.inconclusive(reason: "x").summaryLine.hasPrefix("RESULT: INCONCLUSIVE"))
        #expect(DeviceE2EOutcome.failed(reason: "x").summaryLine.hasPrefix("RESULT: FAIL"))
        #expect(DeviceE2EOutcome.passed(detail: "x").summaryLine.hasPrefix("RESULT: PASS"))
    }

    @Test func passedDetailCanCarryTheUnverifiedScopeCaveat() {
        let outcome = DeviceE2EOutcome.passed(detail: "installed. Not verified by this check: the Ping→Pong UI behavior.")
        #expect(outcome.summaryLine.contains("Not verified"))
    }

    @Test func evidenceIsActuallyCopiedBeforeTheOriginalWouldBeRemoved() throws {
        let fileManager = FileManager.default
        let source = fileManager.temporaryDirectory.appendingPathComponent("e2e-source-\(UUID().uuidString)")
        try fileManager.createDirectory(at: source, withIntermediateDirectories: true)
        try "marker".write(to: source.appendingPathComponent("ContentView.swift"), atomically: true, encoding: .utf8)
        let evidenceRoot = fileManager.temporaryDirectory.appendingPathComponent("e2e-evidence-\(UUID().uuidString)")
        defer {
            try? fileManager.removeItem(at: source)
            try? fileManager.removeItem(at: evidenceRoot)
        }

        let preserved = FailureEvidencePreserver.preserve(
            projectAt: source, reason: "signing failed", evidenceRoot: evidenceRoot)
        let path = try #require(preserved)

        // The claim ("evidence kept at <path>") must be true: the copy actually exists, with the real content,
        // independently of whatever happens to `source` afterward (simulating the original function's `defer`).
        try fileManager.removeItem(at: source)
        #expect(fileManager.fileExists(atPath: path.appendingPathComponent("ContentView.swift").path))
        #expect(try String(contentsOf: path.appendingPathComponent("ContentView.swift"), encoding: .utf8) == "marker")
        #expect(try String(contentsOf: path.appendingPathComponent("FAILURE-REASON.txt"), encoding: .utf8) == "signing failed")
    }

    @Test func aPreservationFailureIsReportedAsNilNotAFalseePath() {
        // A source that does not exist cannot be copied -- the function must say so (nil), never return a path
        // that looks real but isn't.
        let fileManager = FileManager.default
        let missingSource = fileManager.temporaryDirectory.appendingPathComponent("does-not-exist-\(UUID().uuidString)")
        let evidenceRoot = fileManager.temporaryDirectory.appendingPathComponent("e2e-evidence-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: evidenceRoot) }
        #expect(FailureEvidencePreserver.preserve(projectAt: missingSource, reason: "x", evidenceRoot: evidenceRoot) == nil)
    }
}
