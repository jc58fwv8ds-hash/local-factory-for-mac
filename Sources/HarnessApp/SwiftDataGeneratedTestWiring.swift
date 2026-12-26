import Foundation
import HarnessCore

/// The origin point of the wiring (2026-12-26, 監督 instruction "起点配線に進めて"): called from
/// `ProjectValidationSession.start(onComplete:)`, the one place every validation in the app funnels through right
/// before `provider.validate(rootPath:)` actually builds and tests the project — the point where the project's own
/// files (model source) and its Tests folder are both fixed, and Xcode validation has not run yet. Nothing here
/// forces a test to appear: it only ever calls `SwiftDataRoundTripTestSynthesizer.installIfSafe`, which itself
/// refuses to write over anything it did not write itself (`SwiftDataRoundTripTestSynthesizerTests.swift`'s
/// `installIfSafe*` tests).
enum SwiftDataGeneratedTestWiring {
    static func attempt(rootPath: String, support: ProjectValidationSupport?) {
        guard support?.system == .xcode, let containerName = support?.containerName,
              containerName.hasSuffix(".xcodeproj") else { return }
        let testModule = String(containerName.dropLast(".xcodeproj".count))
        let root = URL(fileURLWithPath: rootPath)
        guard let modelFile = Self.firstModelFile(under: root.appendingPathComponent(testModule)),
              let modelSource = try? String(contentsOf: modelFile, encoding: .utf8)
        else { return }
        _ = try? HarnessCore.SwiftDataRoundTripTestSynthesizer.installIfSafe(
            modelSource: modelSource, testModule: testModule,
            testsFolder: root.appendingPathComponent(testModule + "Tests")
        )
    }

    /// The first `.swift` file under the app's own source folder that declares a SwiftData `@Model` type — scoped
    /// to the one shape `SwiftDataRoundTripTestSynthesizer.plan(...)` already understands, not a general search.
    private static func firstModelFile(under folder: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for case let file as URL in enumerator where file.pathExtension == "swift" {
            guard let text = try? String(contentsOf: file, encoding: .utf8), text.contains("@Model") else { continue }
            return file
        }
        return nil
    }
}
