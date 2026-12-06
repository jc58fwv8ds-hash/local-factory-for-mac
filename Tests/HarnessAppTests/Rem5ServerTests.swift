import AppKit
import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

struct Rem5ServerTests {
    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    @Test func rem5IdentifiersNameTheModelFile() {
        #expect(Rem5Server.modelPath(from: "rem5:{home}/Models/q.gguf") == home + "/Models/q.gguf")
        #expect(Rem5Server.modelPath(from: "rem5:/m/q.gguf") == "/m/q.gguf")
        #expect(Rem5Server.modelPath(from: "gguf:/m/q.gguf") == nil)
        #expect(ModelRuntimes.modelFile("gguf:/m/s.gguf") == "/m/s.gguf")
        #expect(ModelRuntimes.modelFile("rem5:/m/q.gguf") == "/m/q.gguf")
        #expect(ModelRuntimes.modelFile("qwen3.8-27b-iq4xs") == nil)
    }

    @Test func eachBackburnerModelNeedsItsOwnServer() {
        #expect(ModelRuntimes.target(backburnerModel: "rem5:/m/q.gguf") == .init(backend: "rem5", model: "/m/q.gguf"))
        #expect(ModelRuntimes.target(backburnerModel: "strata:/s/c.json") == .init(backend: "strata", model: "/s/c.json"))
        #expect(ModelRuntimes.target(backburnerModel: "gguf:/m/s.gguf") == .init(backend: "backburner", model: "/m/s.gguf"))
        #expect(ModelRuntimes.target(backburnerModel: "qwen3.8-27b-iq4xs") == .init(backend: "backburner", model: nil))
        #expect(ModelRuntimes.target(backburnerModel: "helper:qwen3-8b") == nil)
        let request = InferenceRequest(runtime: .backburner, modelIdentifier: "rem5:/m/q.gguf", messages: [.init(role: .user, content: "hi")])
        #expect(ModelRuntimes.target(for: request)?.backend == "rem5")
        #expect(ModelRuntimes.target(for: InferenceRequest(runtime: .ollama, modelIdentifier: "rem5:/m/q.gguf",
                                                           messages: [.init(role: .user, content: "hi")])) == nil)
        #expect(ModelRuntimes.backend("rem5") is ModelRuntimes.Rem5)
        #expect(ModelRuntimes.backend("none") == nil)
    }

    @Test func rem5KeepsResponseFormatOnItsOwnPort() throws {
        let request = InferenceRequest(runtime: .backburner, modelIdentifier: "rem5:/m/q.gguf", messages: [.init(role: .user, content: "hi")],
                                       maximumOutputTokens: 512, structuredOutput: .fileContent)
        let body = try #require(try JSONSerialization.jsonObject(with: InferencePayloadEncoder.body(for: request)) as? [String: Any])
        #expect(body["response_format"] != nil)
        #expect((body["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
        #expect(LocalInferenceService.rem5ChatURL == "http://127.0.0.1:\(Rem5Server.port)/v1/chat/completions")
    }

    private func image() throws -> InferenceImage {
        let data = Data([0, 1, 2, 3])
        let descriptor = VisualAttachmentDescriptor(displayName: "a.png", format: .png, byteCount: data.count, pixelWidth: 1,
                                                    pixelHeight: 1, contentHash: VisualContentHash.sha256Hex(of: data), source: .filePicker)
        return try #require(InferenceImage(descriptor: descriptor, data: data))
    }

    @Test func picturesGoToTheVisionModelOnlyWhenTheCatalogNamesOne() throws {
        let saluki = ModelSelection(identifier: "gguf:/m/saluki.gguf", displayName: "Saluki", runtime: .backburner)
        let withPicture = InferenceRequest(runtime: .backburner, modelIdentifier: "rem5:/m/q.gguf",
            messages: [.init(role: .user, content: "look")], maximumOutputTokens: 120, images: [try image()], temperature: 0)
        let routed = VisionRoute.apply(withPicture, visionModel: saluki)
        #expect(routed.modelIdentifier == saluki.identifier && routed.runtime == .backburner)
        #expect(routed.messages == withPicture.messages && routed.images == withPicture.images)
        #expect(routed.maximumOutputTokens == withPicture.maximumOutputTokens && routed.temperature == 0)
        #expect(routed.structuredOutput == withPicture.structuredOutput && routed.minimumContextTokens == withPicture.minimumContextTokens)
        // no vision model in the catalog: Qwen4 reads the picture itself
        #expect(VisionRoute.apply(withPicture, visionModel: nil) == withPicture)
        // no picture, or not a rem5 model: unchanged
        let text = InferenceRequest(runtime: .backburner, modelIdentifier: "rem5:/m/q.gguf", messages: [.init(role: .user, content: "hi")])
        #expect(VisionRoute.apply(text, visionModel: saluki) == text)
        let other = InferenceRequest(runtime: .backburner, modelIdentifier: "gguf:/m/other.gguf",
                                     messages: [.init(role: .user, content: "look")], images: [try image()])
        #expect(VisionRoute.apply(other, visionModel: saluki) == other)
    }

    @Test func rolesAndTheVisionModelNeedTheirFileOnThisMac() throws {
        let present = FileManager.default.temporaryDirectory.appendingPathComponent("rem5-\(UUID().uuidString).gguf")
        try Data([0]).write(to: present)
        defer { try? FileManager.default.removeItem(at: present) }
        var catalog = PurposeModelCatalog(writing: [
            .init(id: "qwen4", label: "Qwen4", runtime: .backburner, model: "rem5:" + present.path),
            .init(id: "gone", label: "Gone", runtime: .backburner, model: "rem5:/nowhere/q.gguf"),
            .init(id: "saluki", label: "Saluki", runtime: .backburner, model: "gguf:" + present.path)
        ], roles: ["large": "qwen4", "checker": "gone"])
        let defaults = try #require(UserDefaults(suiteName: "rem5-\(UUID().uuidString)"))
        #expect(PurposeModelSettings(defaults: defaults, catalog: catalog).role("large")?.identifier == "rem5:" + present.path)
        #expect(PurposeModelSettings(defaults: defaults, catalog: catalog).role("checker") == nil)
        #expect(PurposeModelSettings(defaults: defaults, catalog: catalog).visionModel == nil)
        catalog.visionModel = "saluki"
        #expect(PurposeModelSettings(defaults: defaults, catalog: catalog).visionModel?.identifier == "gguf:" + present.path)
        catalog.visionModel = "gone"
        #expect(PurposeModelSettings(defaults: defaults, catalog: catalog).visionModel == nil)
    }

    @Test func catalogsWithoutTheVisionKeyStillLoad() throws {
        let json = #"{"writing":[{"id":"q","label":"Q","runtime":"Backburner","model":"rem5:/m/q.gguf"}],"image":[]}"#
        let catalog = try JSONDecoder().decode(PurposeModelCatalog.self, from: Data(json.utf8))
        #expect(catalog.visionModel == nil && catalog.writing.first?.model == "rem5:/m/q.gguf")
    }

    @Test func theServerLogIsKeptUntilItGrowsLarge() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rem5-log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("rem5-server.log")
        try Data(repeating: 65, count: 100).write(to: log)
        Rem5Server.rotate(log, above: 1000)
        #expect(FileManager.default.fileExists(atPath: log.path))
        Rem5Server.rotate(log, above: 10)
        #expect(!FileManager.default.fileExists(atPath: log.path))
        #expect(try Data(contentsOf: log.appendingPathExtension("old")).count == 100)
    }

    @Test func anOptionCanSayItsModelReadsPictures() throws {
        let json = #"{"writing":[{"id":"q","label":"Q","runtime":"Backburner","model":"rem5:/m/q.gguf","seesPictures":true},{"id":"s","label":"S","runtime":"Backburner","model":"gguf:/m/s.gguf"}],"image":[]}"#
        let catalog = try JSONDecoder().decode(PurposeModelCatalog.self, from: Data(json.utf8))
        let qwen4 = try #require(catalog.writing.first?.selection)
        let other = try #require(catalog.writing.last?.selection)
        #expect(VisualModelCapabilityResolver.capabilities(for: qwen4).contains(.imageUnderstanding))
        #expect(!VisualModelCapabilityResolver.capabilities(for: other).contains(.imageUnderstanding))
        #expect(VisualModelRoutingPolicy.decision(for: .understandReference,
                                                  capabilities: VisualModelCapabilityResolver.capabilities(for: qwen4)).route == .visionModel)
    }

    /// Real start → text and picture request → stop against the installed rem5 server. Opt-in: HARNESS_REM5_LIVE=1 (needs
    /// ~/rem5-serve, the Qwen4 GGUF and projector, nothing else on 8080/8088/8090, and the wired limit already raised or a
    /// person at the keyboard for the password dialog).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE"] == "1"))
    func liveStartAnswerSeeAndStop() async throws {
        let model = "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
        let provider = BackburnerAwareInferenceProvider(base: LocalInferenceService())
        var text = ""
        for try await part in await provider.events(for: InferenceRequest(runtime: .backburner, modelIdentifier: model,
            messages: [.init(role: .user, content: "Reply with the single word: ready")], maximumOutputTokens: 16, temperature: 0)) { text += part }
        #expect(text.lowercased().contains("ready"), "\(text)")
        #expect(await Rem5Server.shared.isRunning)
        // a red square, 64 x 64
        let png = try #require(Self.redSquarePNG())
        let descriptor = VisualAttachmentDescriptor(displayName: "red.png", format: .png, byteCount: png.count, pixelWidth: 64,
                                                    pixelHeight: 64, contentHash: VisualContentHash.sha256Hex(of: png), source: .filePicker)
        var seen = ""
        for try await part in await provider.events(for: InferenceRequest(runtime: .backburner, modelIdentifier: model,
            messages: [.init(role: .user, content: "What colour fills this picture? One English word.")], maximumOutputTokens: 16,
            images: [try #require(InferenceImage(descriptor: descriptor, data: png))], temperature: 0)) { seen += part }
        #expect(seen.lowercased().contains("red"), "\(seen)")
        await ModelRuntimes.shared.shutdown()
        try await Task.sleep(for: .seconds(3))
        #expect(!BackburnerServer.portInUse(Rem5Server.port), "server still listening after stop")
    }

    static func redSquarePNG() -> Data? {
        let size = 64
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 3,
                                         hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // the bytes themselves (setColor(.red) converts through a colour space and wrote black pixels, 2026-12-06)
        guard let pixels = rep.bitmapData else { return nil }
        for row in 0..<size { for x in 0..<size {
            let at = row * rep.bytesPerRow + x * 3
            pixels[at] = 255; pixels[at + 1] = 0; pixels[at + 2] = 0
        } }
        return rep.representation(using: .png, properties: [:])
    }
}
