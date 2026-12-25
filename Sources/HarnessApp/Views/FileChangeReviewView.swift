import HarnessCore
import SwiftUI

struct FileChangeReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: FileChangeSession
    @State private var artifactPlanner: ArtifactPlanSession
    @State private var isConfirmingApply = false
    @State private var autopilotRequested = false
    private let startsAutopilotPlan: Bool
    private let initialInstruction: String
    private let writtenFiles: [String]
    @State private var isShowingArtifactPlanner = false
    let onApplied: (AppliedFileChange) -> Void
    let onReverted: (AppliedFileChange) -> Void
    let onValidationStarted: @MainActor () -> Void
    let onValidation: @MainActor @Sendable (ProjectValidationReport) -> Void
    let onRepairProgress: (BuildRepairProgress) -> Void
    let onArtifactPlanStarted: (ArtifactCreationPlan) -> Void
    let onArtifactProgress: (ArtifactCreationPlan) -> Void
    let replanModel: ModelSelection?
    let replanInference: any ModelInferenceProvider
    let replanProject: @MainActor () -> HarnessProject?
    let onApplyReplan: (WorkPlanReplanProposal) -> Bool
    let reviewMode: CreationLoopReviewMode
    let onRequestExternalReview: (ProjectValidationReport, BuildFailureAnalysis?) -> Void

    init(
        rootPath: String,
        model: ModelSelection?,
        editor: any ProjectFileEditing,
        gitCheckpointProvider: any GitCheckpointing,
        inferenceProvider: any ModelInferenceProvider,
        validationProvider: any ProjectValidating,
        initialRelativePath: String? = nil,
        initialInstruction: String = "",
        repairPlan: BuildRepairPlan? = nil,
        currentRepairTargetID: String? = nil,
        artifactPlan: ArtifactCreationPlan? = nil,
        writtenFiles: [String] = [],
        startsAutopilotPlan: Bool = false,
        onAutopilotReport: ((String) -> Void)? = nil,
        onAutopilotEnded: ((Bool, Bool) -> Void)? = nil,
        onApplied: @escaping (AppliedFileChange) -> Void,
        onReverted: @escaping (AppliedFileChange) -> Void,
        onValidationStarted: @escaping @MainActor () -> Void,
        onValidation: @escaping @MainActor @Sendable (ProjectValidationReport) -> Void,
        onRepairProgress: @escaping (BuildRepairProgress) -> Void,
        onArtifactPlanStarted: @escaping (ArtifactCreationPlan) -> Void,
        onArtifactProgress: @escaping (ArtifactCreationPlan) -> Void,
        replanProject: @escaping @MainActor () -> HarnessProject?,
        onApplyReplan: @escaping (WorkPlanReplanProposal) -> Bool,
        reviewMode: CreationLoopReviewMode,
        onRequestExternalReview: @escaping (
            ProjectValidationReport,
            BuildFailureAnalysis?
        ) -> Void,
        onGenerationEvent: @escaping (FileEditGenerationEvent) -> Void,
        onPlanGenerationEvent: @escaping (ArtifactPlanGenerationEvent) -> Void
    ) {
        let newSession = FileChangeSession(
            rootPath: rootPath,
            model: model,
            editor: editor,
            gitCheckpointProvider: gitCheckpointProvider,
            inferenceProvider: inferenceProvider,
            validationProvider: validationProvider,
            initialRelativePath: initialRelativePath,
            initialInstruction: initialInstruction,
            repairPlan: repairPlan,
            currentRepairTargetID: currentRepairTargetID,
            artifactPlan: artifactPlan,
            orchestrator: OrchestratedRunSettings().service,
            onGenerationEvent: onGenerationEvent
        )
        newSession.autopilot.onReport = onAutopilotReport
        newSession.autopilot.onEnded = onAutopilotEnded
        newSession.autopilot.onPlan = onArtifactPlanStarted
        _session = State(initialValue: newSession)
        _artifactPlanner = State(initialValue: ArtifactPlanSession(
            rootPath: rootPath,
            model: model,
            editor: editor,
            inferenceProvider: inferenceProvider,
            onGenerationEvent: onPlanGenerationEvent
        ))
        self.onApplied = onApplied
        self.startsAutopilotPlan = startsAutopilotPlan
        self.initialInstruction = initialInstruction
        self.writtenFiles = writtenFiles
        self.onReverted = onReverted
        self.onValidationStarted = onValidationStarted
        self.onValidation = onValidation
        self.onRepairProgress = onRepairProgress
        self.onArtifactPlanStarted = onArtifactPlanStarted
        self.onArtifactProgress = onArtifactProgress
        self.replanModel = model
        self.replanInference = inferenceProvider
        self.replanProject = replanProject
        self.onApplyReplan = onApplyReplan
        self.reviewMode = reviewMode
        self.onRequestExternalReview = onRequestExternalReview
    }

    var body: some View {
        VStack(spacing: 0) {
            FactoryHead(eyebrow: "Code — Review", title: "ファイルの編集",
                        sub: Text("変更または新規作成の案を、差分確認後に1ファイルだけ保存します。")) {
                Button("閉じる") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 30).padding(.top, 28).padding(.bottom, 20)
            .factoryLine(.bottom)
            HStack(spacing: 0) {
                FileChangeFileList(
                    session: session,
                    onEditingTarget: { isShowingArtifactPlanner = false },
                    onBeginArtifactPlan: { isShowingArtifactPlanner = true }
                )
                .frame(width: 250)
                .overlay(alignment: .trailing) { Rectangle().fill(FactoryDesign.glassLine).frame(width: 1) }
                if isShowingArtifactPlanner {
                    ArtifactPlanComposer(
                        planner: artifactPlanner,
                        existingPaths: session.files.map(\.relativePath),
                        onStart: { startArtifactPlan($0) },
                        onStartAutopilot: { startArtifactPlan($0, autopilot: true) },
                        autopilotRequested: $autopilotRequested
                    )
                } else {
                    FileChangeWorkspacePanel(
                        session: session,
                        isConfirmingApply: $isConfirmingApply,
                        onReverted: onReverted,
                        onValidationStarted: onValidationStarted,
                        onValidation: onValidation,
                        onRepairProgress: onRepairProgress,
                        onArtifactProgress: onArtifactProgress,
                        replanModel: replanModel,
                        replanInference: replanInference,
                        replanProject: replanProject,
                        onApplyReplan: onApplyReplan,
                        reviewMode: reviewMode,
                        onRequestExternalReview: { report, analysis in
                            dismiss()
                            onRequestExternalReview(report, analysis)
                        }
                    )
                }
            }
        }
        .factoryWindow()
        .background(QuittableSheet())
        .frame(minWidth: 920, minHeight: 680)
        .task {
            if session.files.isEmpty { await session.loadFiles() }
            if startsAutopilotPlan, !autopilotRequested, artifactPlanner.plan == nil {
                autopilotRequested = true
                // The project as it is first; the request's plan once it builds and passes (2026-11-10).
                // Two copies of the same work found while checking: their merge is planned, then the request (2026-11-18).
                session.autopilot.onConsolidate = { merge in
                    isShowingArtifactPlanner = true
                    artifactPlanner.instruction = merge + "\n\nそのうえで、もとの依頼: " + initialInstruction
                    artifactPlanner.generate(existingPaths: session.files.map(\.relativePath))
                }
                // The rest of a stopped plan (WorkspaceStore+AutopilotConsumption).
                if session.artifactPlan != nil { return session.autopilot.resume(session, request: initialInstruction) }
                session.autopilot.checkFirst(session, request: initialInstruction, written: writtenFiles, onComplete: onValidation) {
                    isShowingArtifactPlanner = true
                    artifactPlanner.instruction = initialInstruction
                    autopilotRequested = true
                    artifactPlanner.generate(existingPaths: session.files.map(\.relativePath))
                    // A plan that could not even start (no model) ends the run saying so (2026-11-19: it waited an hour).
                    if !artifactPlanner.isGenerating, artifactPlanner.plan == nil {
                        session.autopilot.endRun("使える AI モデルが見つからないので、計画を作れませんでした。サイドバーの「AIモデル」でモデルを選んでから「続けて」と書いてください。")
                    }
                }
            }
        }
        .onDisappear {
            session.autopilot.interrupted()
            session.stopAll()
            artifactPlanner.stop()
        }
        // 「おまかせで作る」 drives the same steps the buttons do (2026-11-10).
        .onChange(of: session.isGenerating) { wasGenerating, isGenerating in
            if wasGenerating && !isGenerating { session.autopilot.generationFinished(session, apply: applyProposal) }
        }
        // A plan that could not be made, in a run asked for in the chat: asked once more, then said in the chat and ended
        // (2026-11-16: 「同じパスが計画内で重複しています」 stood on the screen and the chat waited half an hour).
        .onChange(of: artifactPlanner.isGenerating) { wasGenerating, isGenerating in
            guard wasGenerating, !isGenerating, startsAutopilotPlan, autopilotRequested, artifactPlanner.plan == nil,
                  let error = artifactPlanner.errorMessage else { return }
            let retry = {
                artifactPlanner.generate(existingPaths: session.files.map(\.relativePath))
                // ArtifactPlanComposer's own onChange(of: isGenerating), reacting to this same stop-with-no-plan,
                // clears autopilotRequested in the same update; restored next tick so the plan this retry makes
                // still auto-starts (2026-12-26, Eden B: it silently waited at 「成果物計画を確認してください」 for
                // about 6 minutes instead — found by reading the code, not reproduced on a real screen).
                Task { @MainActor in autopilotRequested = true }
            }
            if let stop = artifactPlanner.modelStop { return session.autopilot.planLost(stop, model: artifactPlanner.model, retry: retry) }
            session.autopilot.planFailed(error, retry: retry)
        }
        // A run asked for in the chat reports there; its screen closes when it ends (2026-11-11).
        .onChange(of: session.autopilot.endedAt) { _, ended in
            if ended != nil, startsAutopilotPlan { dismiss() }
        }
        .onChange(of: session.isApplied) { _, isApplied in
            if isApplied { session.autopilot.applied(session) }
        }
        .onChange(of: session.validation.isRunning) { wasRunning, isRunning in
            if wasRunning && !isRunning { Task { await session.autopilot.validationFinished(session) } }
        }
        .confirmationDialog(
            "この差分を保存しますか？",
            isPresented: $isConfirmingApply,
            titleVisibility: .visible
        ) {
            Button("承認して保存", action: applyProposal)
            Button("キャンセル", role: .cancel) {}
        } message: {
            if let proposal = session.proposal {
                Text(confirmationMessage(for: proposal))
            }
        }
    }

    private func startArtifactPlan(_ plan: ArtifactCreationPlan, autopilot: Bool = false) {
        isShowingArtifactPlanner = false
        Task {
            await session.startArtifactPlan(plan)
            onArtifactPlanStarted(plan)
            if autopilot {
                let names = plan.targets.map { ($0.relativePath as NSString).lastPathComponent }
                session.autopilot.onReport?("計画を立てました。\(names.count) つのファイルを作ったり直したりします: " + names.joined(separator: "、"))
                session.autopilot.start(session)
            }
        }
    }

    private func applyProposal() {
        Task {
            guard let applied = await session.applyProposal() else { return }
            onApplied(applied)
            if let progress = session.repairProgress { onRepairProgress(progress) }
            if let plan = session.artifactPlan { onArtifactProgress(plan) }
            session.startPostEditValidation(
                onStart: onValidationStarted,
                onComplete: onValidation
            )
        }
    }

    private func confirmationMessage(for proposal: FileChangeProposal) -> String {
        let action = proposal.operation == .creation ? "新規作成" : "書き換え"
        return "\(proposal.relativePath)だけを\(action)します（+\(proposal.summary.addedLineCount) / −\(proposal.summary.removedLineCount)）。"
    }
}
