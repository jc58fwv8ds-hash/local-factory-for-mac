import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// Eden B (2026-12-26): a stop before any body arrived (emptyResponse) never recovered on its own. These cover the
/// generic retry that followed: bounded attempts, and no spinning on a failure that keeps repeating unchanged.
struct GenerationRetryPolicyTests {
    @Test func aFirstFailureUnderTheCapIsRetried() {
        #expect(GenerationRetryPolicy.shouldRetry(attempt: 1, reason: "stopped", previousReason: nil))
    }

    @Test func theSameReasonRepeatedDoesNotRetryFurther() {
        #expect(!GenerationRetryPolicy.shouldRetry(attempt: 1, reason: "stopped", previousReason: "stopped"))
    }

    @Test func theAttemptCapStopsRetryingEvenWithADifferentReasonEachTime() {
        #expect(!GenerationRetryPolicy.shouldRetry(
            attempt: GenerationRetryPolicy.maximumAttempts, reason: "b", previousReason: "a"
        ))
        #expect(GenerationRetryPolicy.shouldRetry(
            attempt: GenerationRetryPolicy.maximumAttempts - 1, reason: "b", previousReason: "a"
        ))
    }
}

@MainActor
@Suite(.serialized)
struct ConversationRetryTests {
    private let previous = "次はDailyRecordの具体的なフィールドを決めよう。"

    @Test func aTransportFailureBeforeAnyBodyRetriesOnceAndSucceeds() async throws {
        let fixture = try RetryConversationFixture(previous: previous, failures: 1, error: InferenceError.emptyResponse, finalReply: "仮の案です。")
        defer { fixture.removeFiles() }
        fixture.store.instruction = "続けて"
        fixture.store.submitInstruction()
        await fixture.store.inferenceTask?.value
        #expect(await fixture.provider.requests.count == 2)
        #expect(fixture.store.project.conversation.last?.content == "仮の案です。")
        #expect(fixture.store.project.workItems.first?.status == .completed)
        #expect(fixture.store.project.activity.contains { $0.title == "AIの応答をもう一度試します" })
        #expect(!fixture.store.isGenerating && fixture.store.streamingResponse.isEmpty)
    }

    @Test func theSameFailureRepeatedStopsAfterTheSecondTryWithoutReachingTheCap() async throws {
        let fixture = try RetryConversationFixture(previous: previous, failures: .max, error: InferenceError.emptyResponse, finalReply: "届かない案")
        defer { fixture.removeFiles() }
        fixture.store.instruction = "続けて"
        fixture.store.submitInstruction()
        await fixture.store.inferenceTask?.value
        #expect(await fixture.provider.requests.count == 2)
        #expect(fixture.store.notice?.message == InferenceError.emptyResponse.localizedDescription)
        #expect(fixture.store.project.workItems.first?.status == .needsAttention)
        #expect(!fixture.store.isGenerating && fixture.store.streamingResponse.isEmpty)
    }

    @Test func aDifferentReasonEachTimeStillStopsAtTheAttemptCap() async throws {
        let fixture = try RetryConversationFixture(
            previous: previous, failures: .max,
            errors: [InferenceError.emptyResponse, InferenceError.connectionFailed(.ollama, "x"), InferenceError.connectionFailed(.ollama, "y")],
            finalReply: "届かない案"
        )
        defer { fixture.removeFiles() }
        fixture.store.instruction = "続けて"
        fixture.store.submitInstruction()
        await fixture.store.inferenceTask?.value
        #expect(await fixture.provider.requests.count == GenerationRetryPolicy.maximumAttempts)
        #expect(!fixture.store.isGenerating)
        #expect(fixture.store.project.workItems.first?.status == .needsAttention)
    }
}

@MainActor
private struct RetryConversationFixture {
    let directory: URL
    let repository: WorkspaceRepository
    let provider: RetryInferenceFixture
    let store: WorkspaceStore

    init(previous: String, failures: Int, error: Error? = nil, errors: [Error] = [], finalReply: String) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Harness-Retry-\(UUID().uuidString)", isDirectory: true)
        repository = WorkspaceRepository(fileURL: directory.appendingPathComponent("workspace.json"))
        provider = RetryInferenceFixture(failures: failures, errors: error.map { [$0] } ?? errors, finalReply: finalReply)
        var project = HarnessProject.starter
        project.selectedModel = ModelSelection(identifier: "fixture", displayName: "Fixture", runtime: .ollama)
        project.conversation = [
            ConversationMessage(role: .user, content: "設計の案を短く教えて。まだファイルは変えないでね。"),
            ConversationMessage(role: .assistant, content: previous)
        ]
        try repository.saveLibrary(ProjectLibrary(records: [ProjectRecord(project: project)]))
        store = WorkspaceStore(repository: repository, inferenceProvider: provider)
    }

    func removeFiles() { try? FileManager.default.removeItem(at: directory) }
}

/// The two Eden B gaps fixed alongside the retry: a plan generation that stopped before any body arrived now retries
/// the same way the conversation does, and both a cancelled and a ready plan are recorded (planningCancelled had no
/// activity entry at all; the mid-cut response was never recorded as the user noted).
struct ArtifactCreationPlanWorkflowTests {
    @Test func cancellingPlanGenerationIsRecordedNotSilentlyDropped() {
        var project = HarnessProject.starter
        ArtifactCreationPlanWorkflow.planningCancelled(in: &project)
        #expect(project.activity.first?.title == "成果物計画の生成を停止しました")
        #expect(project.creationLoop.phase == .awaitingInstruction)
    }

    @Test func aReadyPlanIsRecorded() {
        var project = HarnessProject.starter
        ArtifactCreationPlanWorkflow.planningReady(in: &project)
        #expect(project.activity.first?.title == "成果物計画ができました")
        #expect(project.creationLoop.phase == .awaitingUserDecision)
    }
}

@MainActor
struct ArtifactPlanRetryTests {
    @Test func aTransportFailureBeforeAnyBodyRetriesTheSamePlanRequestAndSucceeds() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Harness-PlanRetry-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let provider = RetryInferenceFixture(
            failures: 1, errors: [InferenceError.emptyResponse],
            finalReply: #"{"files":[{"path":"App/One.swift","instruction":"型を定義"}]}"#
        )
        var ready = false
        let session = ArtifactPlanSession(
            rootPath: directory.path, model: .init(identifier: "fixture", displayName: "Fixture", runtime: .backburner),
            editor: ProjectFileEditor(), inferenceProvider: provider
        ) { event in if case .planReady = event { ready = true } }
        session.instruction = "型を足して"
        session.generate(existingPaths: [])
        for _ in 0..<500 where session.isGenerating { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.requests.count == 2)
        #expect(ready && session.plan?.targets.map(\.relativePath) == ["App/One.swift"])
        #expect(session.errorMessage == nil)
    }
}

actor RetryInferenceFixture: ModelInferenceProvider {
    private(set) var requests: [InferenceRequest] = []
    let failures: Int
    let errors: [Error]
    let finalReply: String

    init(failures: Int, errors: [Error], finalReply: String) {
        self.failures = failures
        self.errors = errors
        self.finalReply = finalReply
    }

    func events(for request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
        requests.append(request)
        let attempt = requests.count
        let stream = AsyncThrowingStream<String, Error>.makeStream()
        if attempt <= failures {
            stream.continuation.finish(throwing: errors[(attempt - 1) % errors.count])
        } else {
            stream.continuation.yield(finalReply)
            stream.continuation.finish()
        }
        return stream.stream
    }
}
