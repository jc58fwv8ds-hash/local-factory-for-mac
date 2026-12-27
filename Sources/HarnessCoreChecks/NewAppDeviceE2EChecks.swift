import Foundation
import HarnessCore

/// Acceptance check for the full "instruction to installed-on-a-real-iPhone" path: scaffold a brand-new
/// iPhone app, apply one real instruction-driven edit through the production model (rem5/Qwen4 by default,
/// same as `HARNESS_PRODUCTION_E2E`), then build, install and launch it on a connected physical iPhone
/// through the same `LocalPhysicalDeviceService` the app itself uses. Gated by `HARNESS_NEW_APP_DEVICE_E2E=1`;
/// the rem5 server (127.0.0.1:8088) must already be running, and a developer-mode iPhone must be connected
/// and already signed in with a (free) Apple ID team in Xcode.
enum NewAppDeviceE2EChecks {
    static func run() async throws {
        let model = try EvaluationModelTarget.resolved()
        let fileManager = FileManager.default
        let scratchParent = fileManager.temporaryDirectory
            .appendingPathComponent("Harness-NewApp-Device-E2E-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: scratchParent, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: scratchParent) }

        let productName = "FactoryPingDemo"
        let scaffold = try AppleAppScaffolder().create(AppleAppScaffoldRequest(
            parentDirectoryPath: scratchParent.path,
            productName: productName,
            displayName: "Factory Ping Demo"
        ))
        print("✓ Scaffolded new iPhone app at \(scaffold.rootPath)")

        let editor = ProjectFileEditor()
        let inference = LocalInferenceService()
        let targetRelativePath = "\(productName)/ContentView.swift"
        let document = try await editor.load(rootPath: scaffold.rootPath, relativePath: targetRelativePath)
        let instruction = """
        画面に大きな「Ping」ボタンを1つ置いて、押すと中央のテキストが「Pong! Local Factoryから」に変わるようにして。
        ほかの画面・ファイルは増やさないで。
        """

        let request = InferenceRequest(
            runtime: model.runtime,
            modelIdentifier: model.identifier,
            messages: try FileEditPromptBuilder.messages(document: document, instruction: instruction),
            maximumOutputTokens: InferenceOutputBudget.fileChange(existingBytes: document.content.utf8.count),
            structuredOutput: .fileContent
        )

        let generationStarted = Date()
        var output = ""
        for try await part in await inference.events(for: request) {
            try Task.checkCancellation()
            output += part
            guard output.utf8.count <= 200_000 else {
                throw CheckFailure(description: "New-app instruction edit exceeded the output cap")
            }
        }
        let generationSeconds = Date().timeIntervalSince(generationStarted)
        print("✓ Model produced the edit in \(String(format: "%.1f", generationSeconds))s (\(output.count) chars)")

        let content = try FileEditResponseParser.proposedContent(from: output)
        let proposal = try await editor.makeProposal(document: document, proposedContent: content)
        try await editor.apply(rootPath: scaffold.rootPath, proposal: proposal)
        print("✓ Applied the instruction-driven edit to \(targetRelativePath)")

        let deviceService = LocalPhysicalDeviceService()
        let devices = try await deviceService.listDevices()
        guard let device = devices.first else {
            // No device is a missing precondition, not evidence the install/launch chain works -- must never
            // read as a pass (2026-12-28, chappy実コード監査 P0).
            let outcome = DeviceE2EOutcome.inconclusive(
                reason: "No physical iPhone detected (listDevices() returned none); stopped before device install.")
            print(outcome.summaryLine)
            return
        }
        print("✓ Found device: \(device.name) (\(device.modelName), iOS \(device.osVersion), \(device.connection.displayName))")

        let readiness = try await deviceService.inspect(rootPath: scaffold.rootPath, device: device)
        guard readiness.canRun else {
            let outcome = DeviceE2EOutcome.inconclusive(
                reason: "Device not ready for an automatic install: " +
                    readiness.requirements.map(\.title).joined(separator: "、"))
            print(outcome.summaryLine)
            return
        }

        do {
            let report = try await deviceService.run(rootPath: scaffold.rootPath, device: device) { stage in
                print("… \(stage.displayName)")
            }
            // Install+launch succeeded; this check never taps the Ping button or reads the on-screen text, so
            // the UI behavior itself (does Pong! actually appear) is explicitly out of this check's verified
            // scope (2026-12-28, chappy実コード監査 P0) -- said here rather than left implicit.
            let outcome = DeviceE2EOutcome.passed(
                detail: "Installed and launched \(report.productName) (\(report.bundleIdentifier)) on " +
                    "\(report.deviceName)\(report.profile.map { " [signing profile: \($0)]" } ?? ""). " +
                    "Not verified by this check: the Ping→Pong UI behavior itself (no on-device tap/read).")
            print(outcome.summaryLine)
        } catch {
            // A real failure in signing/build/install/launch must FAIL (throw), not be swallowed into a
            // printed note that still lets the process exit 0 (2026-12-28, chappy実コード監査 P0). The
            // scratch project is about to be removed by this function's own `defer`, so it is copied out to a
            // persistent location first -- the failure's description only claims a path that is actually there.
            let preserved = FailureEvidencePreserver.preserve(
                projectAt: URL(fileURLWithPath: scaffold.rootPath), reason: "\(error)")
            let reason = "\(error.localizedDescription) [\(error)]" +
                (preserved.map { " (project evidence kept at \($0.path))" } ?? " (project evidence could not be preserved)")
            let outcome = DeviceE2EOutcome.failed(reason: reason)
            print(outcome.summaryLine)
            throw CheckFailure(description: outcome.summaryLine)
        }
    }
}
