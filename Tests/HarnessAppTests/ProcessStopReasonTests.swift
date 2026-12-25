import Foundation
import Testing
@testable import HarnessApp

struct ProcessStopReasonTests {
    @Test func aRunningProcessHasNoReasonYet() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["5"]
        try process.run()
        defer { process.terminate(); process.waitUntilExit() }
        #expect(ProcessStopReason.of(process) == nil)
    }

    @Test func aProcessKilledBySignalNamesIt() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        process.terminate()   // SIGTERM (15)
        process.waitUntilExit()
        #expect(ProcessStopReason.of(process) == "シグナル15で終了していました")
    }

    @Test func aProcessThatExitedOnItsOwnNamesItsCode() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/false")
        try process.run()
        process.waitUntilExit()
        #expect(ProcessStopReason.of(process) == "終了コード1で終了していました")
    }

    @Test func nilProcessHasNoReason() {
        #expect(ProcessStopReason.of(nil) == nil)
    }
}
