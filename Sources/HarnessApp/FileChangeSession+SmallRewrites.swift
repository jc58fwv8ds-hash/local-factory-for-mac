import Foundation
import HarnessCore

/// The code was changed after a vague request had been read: its lines no longer stand there.
struct SmallRewritesLost: LocalizedError {
    var errorDescription: String? { "直す所を選んだあとに、コードが変わりました" }

    /// The screen goes on when it sees the work end; begun and ended within one update of it, neither would be seen.
    static let pause = Duration.milliseconds(300)
}

extension FileChangeSession {
    /// A file whose new lines came with the plan (VagueRequest) is written as they say, without a model. False for any other.
    func writesSmallRewrites() -> Bool {
        let request = artifactPlan?.instruction
        guard let document, !isCreatingNewFile,
              case let path = document.relativePath, VagueRequest.rewrites(in: request).contains(where: { $0.path == path }) else { return false }
        isGenerating = true
        errorMessage = nil
        proposal = nil
        onGenerationEvent(.started(aiInstruction))
        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: SmallRewritesLost.pause)
                // Already written before a stop: unchanged, as for any file.
                guard let content = VagueRequest.rewritten(document.content, path: path, by: request)
                        ?? (VagueRequest.undone(document.content, path: path, by: request) == nil ? nil : document.content) else { throw SmallRewritesLost() }
                let change = try await editor.makeProposal(document: document, proposedContent: content)
                try Task.checkCancellation()
                proposedContent = content
                proposal = change
                presentationMode = .diff
                onGenerationEvent(.proposalReady)
            } catch is CancellationError {
                errorMessage = "変更案の作成を停止しました。"
                onGenerationEvent(.cancelled)
            } catch {
                generationFailed(error)
            }
            finishGeneration()
        }
        return true
    }
}
