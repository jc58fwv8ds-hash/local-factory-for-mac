import Foundation
import HarnessCore

/// The origin point of the wiring (2026-12-26, 監督 instruction "起点配線に進めて"): called from
/// `ProjectValidationSession.start(onComplete:)`, the one place every validation in the app funnels through right
/// before `provider.validate(rootPath:)` actually builds and tests the project — the point where the project's own
/// files (model source) and its Tests folder are both fixed, and Xcode validation has not run yet. Nothing here
/// forces a test to appear: it only ever calls `SwiftDataRoundTripTestSynthesizer.installAllIfSafe`, which itself
/// refuses to write over anything it did not write itself (`SwiftDataRoundTripTestSynthesizerTests.swift`'s
/// `installIfSafe*`/`installAllIfSafe*` tests).
///
/// Covers every `@Model` type found, not just one (2026-12-26, 監督 instruction「複数@Model型がある場合の扱い」):
/// both every model declared in the same file (`installAllIfSafe` itself) and every model declared in a *different*
/// file under the app's own source folder (the loop below) — a model whose own file this round's extraction can't
/// resolve into a `Plan` is simply skipped, never blocking the files for the other models.
enum SwiftDataGeneratedTestWiring {
    static func attempt(rootPath: String, support: ProjectValidationSupport?) {
        guard support?.system == .xcode, let containerName = support?.containerName,
              containerName.hasSuffix(".xcodeproj") else { return }
        let testModule = String(containerName.dropLast(".xcodeproj".count))
        let root = URL(fileURLWithPath: rootPath)
        let testsFolder = root.appendingPathComponent(testModule + "Tests")
        for modelFile in Self.modelFiles(under: root.appendingPathComponent(testModule)) {
            guard let modelSource = try? String(contentsOf: modelFile, encoding: .utf8) else { continue }
            _ = try? HarnessCore.SwiftDataRoundTripTestSynthesizer.installAllIfSafe(
                modelSource: modelSource, testModule: testModule, testsFolder: testsFolder
            )
        }
    }

    /// Every `.swift` file under the app's own source folder that declares at least one SwiftData `@Model` type —
    /// scoped to the one shape `SwiftDataRoundTripTestSynthesizer.plans(...)` already understands, not a general
    /// search. More than one such file covers models that live in separate files, not only models that share one.
    private static func modelFiles(under folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        var files: [URL] = []
        for case let file as URL in enumerator where file.pathExtension == "swift" {
            guard let text = try? String(contentsOf: file, encoding: .utf8), text.contains("@Model") else { continue }
            files.append(file)
        }
        return files
    }
}
