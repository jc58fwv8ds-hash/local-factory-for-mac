import Foundation
import HarnessCore
import HarnessWire
import Testing
@testable import HarnessApp

/// `WorksModel.attachVoiced`(2026-12-24, GUI parity G1「動画への音声付け」): registers a file `WorkVoiceOver` made
/// itself as a new work hanging from the original, the same way `instruct` would — without going through the model.
@MainActor
struct WorkVoiceOverTests {
    /// Seeds the conversation with a real generating note for an original video (the way the model pipeline would
    /// leave it), so `WorkCatalog` reconstructs it as a proper `Work` that a derived one can actually hang from.
    private func makeStoreAndWork() throws -> (store: WorkspaceStore, works: WorksModel, work: Work, base: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("work-voice-over-\(UUID())")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        let projectID = UUID()
        let askID = UUID()
        let original = base.appendingPathComponent("\(askID.uuidString.prefix(8))-original.mp4")
        try Data("mp4".utf8).write(to: original)
        var record = ProjectRecord(project: HarnessProject(id: projectID, name: "動画", summary: "動画", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        record.project.conversation = [ConversationMessage(id: askID, role: .user, content: "海辺の動画を作って"),
                                       ConversationMessage(role: .assistant, content: "動画ができました(テスト)。保存先: \(original.path)")]
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))
        let store = WorkspaceStore(repository: repository)
        let works = WorksModel(linksFile: base.appendingPathComponent("work-links.json"))
        let seeded = WorkCatalog.works(in: store.library.activeRecords, jobs: [], links: works.links, exists: { _ in true })
        let work = try #require(seeded.first { $0.file?.path == original.path })
        return (store, works, work, base)
    }

    @Test func aFileNamedWithTheAskIDBecomesADerivedWorkOfTheOriginal() throws {
        let (store, works, work, base) = try makeStoreAndWork()
        defer { try? FileManager.default.removeItem(at: base) }
        let askID = UUID()
        let output = base.appendingPathComponent("\(askID.uuidString.prefix(8))-声付け.mp4")
        try Data("mp4".utf8).write(to: output)

        let ok = works.attachVoiced(output, askID: askID, text: "こんにちは", derivedFrom: work, in: store)
        #expect(ok)

        let contents = store.project.conversation.map(\.content)
        #expect(contents.contains { $0.contains("声を付ける") && $0.contains("こんにちは") })
        #expect(GeneratedMedia.lastFile(.video, in: contents, exists: { _ in true })?.path == output.path)

        let all = WorkCatalog.works(in: store.library.activeRecords, jobs: [], links: works.links, exists: { _ in true })
        let made = try #require(all.first { $0.file?.path == output.path })
        #expect(made.parentID == work.id, "派生先の work に紐づいていない")
    }

    @Test func aFileWithTheWrongNameIsRejectedAndNothingChanges() throws {
        let (store, works, work, base) = try makeStoreAndWork()
        defer { try? FileManager.default.removeItem(at: base) }
        let before = store.project.conversation.count
        let output = base.appendingPathComponent("mismatched-声付け.mp4")

        let ok = works.attachVoiced(output, askID: UUID(), text: "こんにちは", derivedFrom: work, in: store)
        #expect(!ok)
        #expect(store.project.conversation.count == before)
        #expect(works.links.isEmpty)
    }
}
