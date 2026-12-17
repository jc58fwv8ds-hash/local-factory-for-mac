import Foundation
@testable import HarnessExecution
import Testing

struct ObservationToolboxTests {
    func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("observation-toolbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("logs"),
                                                withIntermediateDirectories: true)
        try "first line\nTCC denied for screen capture\nthird line\n"
            .write(to: root.appendingPathComponent("logs/app.log"), atomically: true, encoding: .utf8)
        try "SECRET=1\n".write(to: root.appendingPathComponent(".env"),
                               atomically: true, encoding: .utf8)
        let plist: [String: Any] = ["NSExtension": ["NSExtensionPointIdentifier": "com.apple.AudioUnit-UI"]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: root.appendingPathComponent("Info.plist"))
        let ips = """
        {"app_name":"Sample","timestamp":"2026-12-17 10:00:00.00 +0900"}
        {"procName":"Sample","exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},\
        "termination":{"namespace":"SIGNAL","code":5},"faultingThread":0,\
        "threads":[{"name":"main","frames":[{"imageIndex":0,"symbol":"assertionFailure"},{"imageIndex":0,"symbol":"main"}]}],\
        "binaryImages":[{"name":"Sample"}]}
        """
        try ips.write(to: root.appendingPathComponent("crash.ips"), atomically: true, encoding: .utf8)
        return root
    }

    @Test func readIsLineNumberedAndJailed() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let toolbox = ObservationToolbox(root: root)
        let read = await toolbox.perform(.init(kind: "read", path: "logs/app.log", startLine: 2, lineCount: 1))
        #expect(read.ok)
        #expect(read.text.contains("2: TCC denied"))
        let escape = await toolbox.perform(.init(kind: "read", path: "../outside.txt"))
        #expect(!escape.ok)
        let absolute = await toolbox.perform(.init(kind: "read", path: "/etc/hosts"))
        #expect(!absolute.ok)
    }

    @Test func credentialShapedFilesAreRefused() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let toolbox = ObservationToolbox(root: root)
        let result = await toolbox.perform(.init(kind: "read", path: ".env"))
        #expect(!result.ok)
        #expect(!result.text.contains("SECRET"))
    }

    @Test func searchFindsAcrossFilesWithLocations() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let toolbox = ObservationToolbox(root: root)
        let result = await toolbox.perform(.init(kind: "search", path: ".", pattern: "tcc denied"))
        #expect(result.ok)
        #expect(result.text.contains("logs/app.log:2:"))
    }

    @Test func plistKeyPathReadsNestedValues() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let toolbox = ObservationToolbox(root: root)
        let result = await toolbox.perform(.init(
            kind: "plist", path: "Info.plist", keyPath: "NSExtension.NSExtensionPointIdentifier"))
        #expect(result.ok)
        #expect(result.text == "com.apple.AudioUnit-UI")
    }

    @Test func crashSummaryNamesExceptionAndFaultingFrames() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let toolbox = ObservationToolbox(root: root)
        let result = await toolbox.perform(.init(kind: "crash", path: "crash.ips"))
        #expect(result.ok)
        #expect(result.text.contains("SIGTRAP"))
        #expect(result.text.contains("assertionFailure"))
    }

    @Test func liveCommandsAreOffByDefaultAndAllowlistedWhenOn() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let off = ObservationToolbox(root: root)
        #expect(!(await off.perform(.init(kind: "command", name: "power"))).ok)
        let on = ObservationToolbox(root: root, allowLiveCommands: true)
        #expect(!(await on.perform(.init(kind: "command", name: "rm"))).ok)
        #expect(!(await on.perform(.init(kind: "command", name: "logShow", process: "x; rm -rf /"))).ok)
        let power = await on.perform(.init(kind: "command", name: "power"))
        #expect(power.ok)
        #expect(power.text.contains("pmset"))
    }
}
