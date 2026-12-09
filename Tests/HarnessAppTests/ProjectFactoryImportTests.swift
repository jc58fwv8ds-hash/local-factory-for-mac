import Foundation
import HarnessCore
import Testing

struct ProjectFactoryImportTests {
    @Test func importedExistingProjectsStartWithoutConceptStageTemplateItems() throws {
        let record = try ProjectFactory().makeRecord(
            from: ProjectDraft(name: "既存アプリ", targets: [.macOS]),
            origin: .imported,
            sourceLocation: "/tmp/existing-app"
        )

        #expect(record.project.workItems.isEmpty)
        // An existing project is not blocked from the final validation by template items it never asked for.
        var project = record.project
        CreationLoopWorkflow.completedValidation(succeeded: true, in: &project)
        #expect(CreationCompletionPolicy.readiness(for: project).isReady)
    }

    @Test func newlyCreatedProjectsStillGetTheConceptStageTemplateItems() throws {
        let record = try ProjectFactory().makeRecord(
            from: ProjectDraft(name: "新しいアプリ")
        )

        #expect(record.project.workItems.count == 2)
    }
}
