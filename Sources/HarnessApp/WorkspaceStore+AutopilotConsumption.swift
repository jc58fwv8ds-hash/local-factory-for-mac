import Foundation
import HarnessCore

/// Consuming 「おまかせ」 requests in the store, not in a view (2026-12-16: the only consumer was
/// ActivityInspectorView's onChange, so with the inspector hidden a code-chat request answered
/// 「おまかせで進めます」 and then sat pending forever — no model call, no file edit).
extension WorkspaceStore {
    /// Starts the pending request through the same beginFileEdit route the inspector used. Returns true when a
    /// request was consumed. Safe to call repeatedly: the request is taken (cleared) before it starts, a run
    /// already open keeps the next request pending until it closes, and a consumed request id never runs twice.
    @discardableResult
    func consumePendingAutopilotRequest(requests: AutopilotRequests = .shared) -> Bool {
        autopilotConsumption(requests: requests) == .consumed
    }

    func autopilotConsumption(requests: AutopilotRequests = .shared) -> AutopilotRequests.Consumption {
        guard let request = requests.pending else { return .notOwned }
        guard let record = library.records.first(where: { $0.id == request.projectID }) else {
            return .notOwned
        }
        // While 「書き込み先を選ぶ」 is open a request from elsewhere waits: two sheets cannot be up at once.
        guard autopilotFileEditContext == nil, !isPresentingAutopilotExternalReview, chatAutopilot.choice == nil else { return .busy }
        guard !consumedAutopilotRequestIDs.contains(request.id) else {
            _ = requests.takePending()
            return .consumed
        }
        _ = requests.takePending()
        consumedAutopilotRequestIDs.insert(request.id)
        if consumedAutopilotRequestIDs.count > 200 { consumedAutopilotRequestIDs = [request.id] }
        guard let root = record.sourceLocation else {
            requests.forgetRun(projectID: record.id)
            note("ソースフォルダが接続されていないため、おまかせの依頼を実行できませんでした。"
                + "プロジェクトにソースフォルダを接続してから、もう一度書いてください。", to: record.id)
            return .consumed
        }
        requests.startsRun(request.text, chatID: chatAutopilot.asking[record.id]?.chatID, projectID: record.id)
        var plan: ArtifactCreationPlan?, written: [String] = []
        switch requests.rest(of: record) {
        case .files(let stopped): plan = stopped
        case .check(let files): written = files; FileChangeAutopilot.setPendingRepair(true, root: root)
        case nil: break
        }
        beginFileEdit(
            record,
            initialInstruction: AutopilotPurpose.instruction(request.text, summary: record.project.summary, root: root),
            artifactPlan: plan, writtenFiles: written, startsAutopilotPlan: true)
        return autopilotFileEditContext != nil ? .consumed : .busy
    }

    /// The store-owned form of the inspector's beginFileEdit: the context lives here and the app scene presents
    /// it, so execution does not depend on which views happen to be mounted.
    func beginFileEdit(
        _ record: ProjectRecord,
        initialInstruction: String = "",
        artifactPlan: ArtifactCreationPlan? = nil,
        writtenFiles: [String] = [],
        startsAutopilotPlan: Bool = false
    ) {
        guard let rootPath = record.sourceLocation else { return }
        autopilotFileEditContext = FileEditContext(
            projectID: record.id,
            rootPath: rootPath,
            model: record.project.selectedModel ?? WorkspaceStore.automaticModel,
            initialRelativePath: nil,
            initialInstruction: initialInstruction,
            repairPlan: nil,
            currentRepairTargetID: nil,
            artifactPlan: artifactPlan,
            writtenFiles: writtenFiles,
            startsAutopilotPlan: startsAutopilotPlan
        )
    }

    /// External review asked from the autopilot sheet: close the edit sheet first, then present the review.
    func beginAutopilotExternalReview(
        projectID: UUID,
        rootPath: String,
        report: ProjectValidationReport,
        analysis: BuildFailureAnalysis?
    ) {
        isPresentingAutopilotExternalReview = true
        autopilotFileEditContext = nil
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.autopilotExternalReviewContext = ExternalReviewContext(
                projectID: projectID,
                rootPath: rootPath,
                report: report,
                analysis: analysis
            )
        }
    }
}
