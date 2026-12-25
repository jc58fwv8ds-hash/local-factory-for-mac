import Foundation
import HarnessCore

extension WorkspaceStore {
    /// Transient quality checking belongs to one accepted instruction and one checkpoint.
    func generateConversationResponse(
        for project: HarnessProject,
        model: ModelSelection,
        sourceContext: SourceContextSnapshot?,
        images: [InferenceImage] = [],
        documents: [DocumentText] = [],
        deliveryMode: ConversationDeliveryMode = .screen
    ) async throws {
        let request = InferenceRequest(
            runtime: model.runtime,
            modelIdentifier: model.identifier,
            messages: ProjectPromptBuilder.messages(
                for: project,
                sourceContext: sourceContext,
                visualAttachments: images.map(\.descriptor),
                visualTextTranscripts: images.compactMap(\.recognizedText),
                documentTexts: documents,
                deliveryMode: deliveryMode,
                voiceProfile: deliveryMode == .voice
                    ? voiceLibrary.selectedProfile
                    : nil,
                isChat: workspaceMode == .chat
            ),
            maximumOutputTokens: InferenceOutputBudget.conversation,
            images: images
        )
        let continuation = ContinuationResponsePolicy(project: project)
        let rephrase = ConversationRephrasePolicy(project: project)
        let sentenceCount = ConversationSentenceCountPolicy(project: project)
        generationPhase = .generating
        try await streamConversationResponse(request, projectID: project.id, model: model, allowsRetry: true)
        // A refusal by mistake is answered again by the model chosen for refusals (settings, 2026-11-02).
        if ModelRefusal.looksLikeRefusal(streamingResponse),
           let fallback = ContentGuardSettings().refusalFallback(catalog: purposeSettings.catalog), fallback != model {
            streamingResponse = ""
            try await streamConversationResponse(InferenceRequest(runtime: fallback.runtime, modelIdentifier: fallback.identifier,
                messages: request.messages, maximumOutputTokens: request.maximumOutputTokens, images: images),
                projectID: project.id, model: fallback, allowsRetry: true)
            return
        }
        let revisionRequest: InferenceRequest?
        if continuation?.repeats(streamingResponse) == true {
            revisionRequest = continuation?.refinementRequest(from: request)
        } else if rephrase?.repeats(streamingResponse) == true {
            revisionRequest = rephrase?.refinementRequest(
                from: request, response: streamingResponse
            )
        } else if sentenceCount?.validationError(for: streamingResponse) != nil {
            revisionRequest = sentenceCount?.refinementRequest(
                from: request, response: streamingResponse
            )
        } else {
            revisionRequest = nil
        }
        guard let revisionRequest else { return }

        generationPhase = .revisingResponse
        streamingResponse = ""
        try await streamConversationResponse(revisionRequest, projectID: project.id, model: model, allowsRetry: false)
        if continuation?.repeats(streamingResponse) == true {
            throw InferenceError.repeatedResponse
        }
        if rephrase?.repeats(streamingResponse) == true {
            throw InferenceError.unchangedRephrase
        }
        if let error = sentenceCount?.validationError(for: streamingResponse) {
            throw error
        }
    }

    /// `allowsRetry` is true only for an original attempt, never for a request that is itself already a revision of an
    /// earlier answer (that one-time revision keeps its own, separate guarantee of exactly one further try).
    private func streamConversationResponse(
        _ request: InferenceRequest,
        projectID: UUID,
        model: ModelSelection,
        allowsRetry: Bool
    ) async throws {
        var attempt = 0
        var previousReason: String?
        while true {
            attempt += 1
            try Task.checkCancellation()
            do {
                var timer = InferenceResponseTimer(request: request)
                let events = await inferenceProvider.events(for: request)
                var rawResponse = ""
                for try await delta in events {
                    try Task.checkCancellation()
                    rawResponse += delta
                    streamingResponse = ConversationResponseText.visibleText(rawResponse, isComplete: false)
                    timer.observe(hasVisibleContent: !streamingResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                // A cancelled stream may finish normally; EOF is not proof of completion.
                try Task.checkCancellation()
                streamingResponse = ConversationResponseText.visibleText(rawResponse)
                if GeneratedMedia.claimsUnmadeFile(streamingResponse) {
                    streamingResponse = "作っていません。下のメニューを「画像を作る」か「動画を作る」にして、もう一度送ってください。"
                }
                timer.observe(hasVisibleContent: !streamingResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                generationTimings.append(timer.measurement())
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A stop before any body arrives (emptyResponse) or a dropped connection does not retry on its own
                // otherwise (GenerationRetryPolicy, 2026-12-26: Eden B). Retried unchanged; a repeated reason ends it.
                let reason = error.localizedDescription
                guard allowsRetry, GenerationRetryPolicy.shouldRetry(attempt: attempt, reason: reason, previousReason: previousReason) else {
                    throw error
                }
                previousReason = reason
                streamingResponse = ""
                library.updateProject(projectID) { project in
                    ProjectInferenceWorkflow.retrying(reason: reason, attempt: attempt, model: model, in: &project)
                }
                persist()
            }
        }
    }
}
