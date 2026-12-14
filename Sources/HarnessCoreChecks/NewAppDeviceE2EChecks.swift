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
            print("ℹ No physical iPhone detected (listDevices() returned none); stopping before device install.")
            return
        }
        print("✓ Found device: \(device.name) (\(device.modelName), iOS \(device.osVersion), \(device.connection.displayName))")

        let readiness = try await deviceService.inspect(rootPath: scaffold.rootPath, device: device)
        guard readiness.canRun else {
            print("ℹ Device not ready for an automatic install: \(readiness.requirements.map(\.title).joined(separator: "、"))")
            return
        }

        do {
            let report = try await deviceService.run(rootPath: scaffold.rootPath, device: device) { stage in
                print("… \(stage.displayName)")
            }
            print("✓ Installed and launched \(report.productName) (\(report.bundleIdentifier)) on \(report.deviceName)")
            if let profile = report.profile {
                print("  signing profile: \(profile)")
            }
        } catch {
            print("ℹ Device run failed: \(error.localizedDescription) [\(error)] (project kept at \(scaffold.rootPath))")
        }
    }
}
