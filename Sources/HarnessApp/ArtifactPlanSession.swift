import Foundation
import HarnessCore
import Observation

enum ArtifactPlanGenerationEvent {
    case started
    case planReady
    case cancelled
    case failed(String)
}

@MainActor
@Observable
final class ArtifactPlanSession {
    var instruction = ""
    var plan: ArtifactCreationPlan?
    var isGenerating = false
    var errorMessage: String?
    /// Set when the plan is missing because the model itself stopped.
    private(set) var modelStop: Error?

    @ObservationIgnored private let rootPath: String
    @ObservationIgnored let model: ModelSelection?
    @ObservationIgnored private let editor: any ProjectFileEditing
    @ObservationIgnored private let inferenceProvider: any ModelInferenceProvider
    @ObservationIgnored private let onGenerationEvent: (ArtifactPlanGenerationEvent) -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    init(
        rootPath: String,
        model: ModelSelection?,
        editor: any ProjectFileEditing,
        inferenceProvider: any ModelInferenceProvider,
        onGenerationEvent: @escaping (ArtifactPlanGenerationEvent) -> Void
    ) {
        self.rootPath = rootPath
        self.model = model
        self.editor = editor
        self.inferenceProvider = inferenceProvider
        self.onGenerationEvent = onGenerationEvent
    }

    var canGenerate: Bool {
        model != nil
            && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isGenerating
    }

    func generate(existingPaths: [String]) {
        guard canGenerate, let model else { return }
        let cleanedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        isGenerating = true
        (errorMessage, modelStop) = (nil, nil)
        plan = nil
        onGenerationEvent(.started)

        task = Task { [weak self] in
            guard let self else { return }
            do {
                // A vague request that was read already carries its lines: there is nothing left to plan.
                if !VagueRequest.rewrites(in: cleanedInstruction).isEmpty {
                    try await Task.sleep(for: SmallRewritesLost.pause)
                    plan = VagueRequest.plan(for: cleanedInstruction, rootURL: URL(fileURLWithPath: rootPath))
                    guard plan != nil else { throw SmallRewritesLost() }
                    onGenerationEvent(.planReady)
                    return (isGenerating, task) = (false, nil)
                }
                let messages = try ArtifactPlanPromptBuilder.messages(
                    instruction: cleanedInstruction,
                    existingPaths: existingPaths,
                    codeOutline: ProjectOutline.overview(projectRoot: URL(fileURLWithPath: rootPath)),
                    platformReference: SDKSwiftInterfaceLookup.shared.projectReference(rootURL: URL(fileURLWithPath: rootPath))
                )
                let request = InferenceRequest(
                    runtime: model.runtime,
                    modelIdentifier: model.identifier,
                    messages: messages,
                    maximumOutputTokens: InferenceOutputBudget.artifactPlan,
                    structuredOutput: .artifactPlan
                )
                // A stop before any body arrives (emptyResponse) or a dropped connection does not retry on its own
                // (GenerationRetryPolicy, 2026-12-26: Eden B). `request` itself is retried unchanged; a repeated reason
                // ends the attempts rather than asking the same thing again.
                var attempt = 0
                var previousReason: String?
                while true {
                    attempt += 1
                    do {
                        var response = ""
                        let events = await inferenceProvider.events(for: request)
                        for try await delta in events {
                            try Task.checkCancellation()
                            response += delta
                        }
                        try Task.checkCancellation()
                        let parsedPlan = try ArtifactPlanResponseParser.plan(
                            from: response,
                            instruction: cleanedInstruction,
                            existingPaths: existingPaths
                        )
                        let existingSet = Set(existingPaths.map { $0.lowercased() })
                        for target in parsedPlan.targets where !existingSet.contains(target.relativePath.lowercased()) {
                            try await editor.validateCreationPath(
                                rootPath: rootPath,
                                relativePath: target.relativePath
                            )
                            try Task.checkCancellation()
                        }
                        plan = MeasuredLookCheck.completed(parsedPlan, rootURL: URL(fileURLWithPath: rootPath))
                        onGenerationEvent(.planReady)
                        break
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        let reason = error.localizedDescription
                        guard GenerationRetryPolicy.shouldRetry(attempt: attempt, reason: reason, previousReason: previousReason) else { throw error }
                        previousReason = reason
                    }
                }
            } catch is CancellationError {
                errorMessage = "成果物計画の生成を停止しました。"
                onGenerationEvent(.cancelled)
            } catch {
                modelStop = ModelStop.isOne(error) ? error : nil
                errorMessage = error.localizedDescription
                onGenerationEvent(.failed(error.localizedDescription))
            }
            isGenerating = false
            task = nil
        }
    }

    func stop() {
        task?.cancel()
    }
}
