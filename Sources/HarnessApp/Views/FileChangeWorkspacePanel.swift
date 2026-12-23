import HarnessCore
import SwiftUI

struct FileChangeWorkspacePanel: View {
    @Bindable var session: FileChangeSession
    @Binding var isConfirmingApply: Bool
    let onReverted: (AppliedFileChange) -> Void
    let onValidationStarted: @MainActor () -> Void
    let onValidation: @MainActor @Sendable (ProjectValidationReport) -> Void
    let onRepairProgress: (BuildRepairProgress) -> Void
    let onArtifactProgress: (ArtifactCreationPlan) -> Void
    let replanModel: ModelSelection?
    let replanInference: any ModelInferenceProvider
    let replanProject: @MainActor () -> HarnessProject?
    let onApplyReplan: (WorkPlanReplanProposal) -> Bool
    let reviewMode: CreationLoopReviewMode
    let onRequestExternalReview: (ProjectValidationReport, BuildFailureAnalysis?) -> Void

    var body: some View {
        if session.document != nil || session.isCreatingNewFile {
            VStack(alignment: .leading, spacing: 14) {
                fileHeader
                FileRepairPlanPanel(session: session, onProgress: onRepairProgress)
                ArtifactCreationPlanPanel(session: session, onProgress: onArtifactProgress)
                aiComposer
                modePicker
                editorOrDiff
                // Scrolls inside the sheet so a long failure report cannot push 「完了」 out of the window (2026-11-10).
                ScrollView {
                    FileChangeValidationPanel(
                        validation: session.validation,
                        isEnabled: Binding(
                            get: { session.shouldValidateAfterApply },
                            set: { session.shouldValidateAfterApply = $0 }
                        ),
                        isApplied: session.isApplied,
                        requiresFinalPlanValidation: session.artifactPlan != nil,
                        onRetry: retryValidation,
                        replanModel: replanModel,
                        replanInference: replanInference,
                        replanProject: replanProject,
                        onApplyReplan: onApplyReplan,
                        reviewMode: reviewMode,
                        onRequestExternalReview: onRequestExternalReview,
                        onContinueRepair: { plan in Task { await session.continueRepair(with: plan) } }
                    )
                }
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: true)
                if let error = session.errorMessage { FactoryAttention(title: "進めませんでした", lines: [error], isFailure: true) }
                if let run = session.orchestratedOutcome { orchestratedSummary(run) }
                footer
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
        } else {
            Text("左から編集するファイルを選ぶか、成果物の計画を作ってください。").factoryCaption()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func orchestratedSummary(_ run: OrchestratedEditOutcome) -> some View {
        Text("オーケストレーター実行（実験）：テスト通過（\(run.testsPassedResult)）。要件検証は未完了です。"
             + (session.isApplied ? "変更は適用済みで、あとからまとめて元に戻せます。" : "承認するまでプロジェクトは変わりません。"))
            .factoryCaption().fixedSize(horizontal: false, vertical: true)
        if !session.relatedProposals.isEmpty { relatedChanges }
    }

    /// The other files of the same change: reviewed here and applied or reverted together with the file above.
    private var relatedChanges: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ほかに変更されるファイル（\(session.relatedProposals.count)件、"
                 + (session.isApplied ? "適用済みで、まとめて取り消しできます" : "承認するとまとめて適用・取り消しされます") + "）").factoryCaption()
            ForEach(session.relatedProposals, id: \.relativePath) { related in
                FactoryFold(title: related.relativePath + (related.operation == .creation ? "（新規）" : "")) {
                    FileDiffPreview(proposal: related).frame(minHeight: 120, maxHeight: 260)
                }
            }
        }
    }

    private var fileHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                if session.isCreatingNewFile {
                    TextField("", text: Binding(get: { session.newFileRelativePath }, set: { session.updateNewFileRelativePath($0) }),
                              prompt: Text("例：Sources/NewFeature.swift").foregroundStyle(FactoryDesign.dim))
                        .textFieldStyle(.plain)
                        .padding(.bottom, 6)
                        .factoryLine(.bottom, FactoryDesign.glassLineStrong)
                        .accessibilityLabel("新しいファイルの場所")
                        .disabled(session.isBusy || session.isApplied || session.artifactPlan != nil)
                } else if let document = session.document {
                    Text(document.relativePath).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if session.isApplied { Text("保存済み").factoryCaption() }
            }
            .font(.system(size: 13, design: .monospaced)).foregroundStyle(.white)
            Text(session.isCreatingNewFile
                 ? "既存フォルダ内へ1ファイルだけ作成します。同名ファイルがあれば上書きせず停止します。"
                 : "削除は行いません。保存直前に元ファイルの競合を再確認します。").factoryCaption()
        }
    }

    private var aiComposer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                FactoryField(prompt: "作りたいもの、直したいことを書く（例：エラー処理を追加して）", text: $session.aiInstruction, lineLimit: 1...6)
                    .disabled(session.isBusy || session.isApplied || session.autopilot.isOn)
                // Clears the last instruction in one press (2026-11-10).
                if !session.aiInstruction.isEmpty && !session.isBusy && !session.autopilot.isOn {
                    FactoryTextLink(title: "消す", isDim: true) { session.aiInstruction = "" }
                        .accessibilityLabel("指示を消す")
                        .accessibilityIdentifier(HarnessAccessibilityID.fileChangeClearInstruction)
                }
                if session.autopilot.isOn {
                    Button("止める") { session.autopilot.stop(session) }
                } else {
                    Button(session.isGenerating ? "停止" : "案だけ作る") { session.isGenerating ? session.stopAI() : session.askAI() }
                        .disabled(!session.isGenerating && !session.canAskAI)
                        .help(session.model == nil ? "先にAIモデルを選択してください" : "選択中のローカルAIで案を作り、保存は自分で確かめてから行います")
                    Button("おまかせで作る →") { session.autopilot.start(session) }
                        .buttonStyle(.factoryMain)
                        .disabled(!session.canAskAI)
                        .help("案を作り、保存し、ビルドとテストで確かめ、失敗したら直す(最大\(FileChangeAutopilot.maximumRepairRounds)回)までを自動で行います。保存のたびに戻せる地点を残します。")
                        .accessibilityIdentifier(HarnessAccessibilityID.fileChangeAutopilot)
                }
            }
            .padding(.vertical, 12)
            .factoryLine(.top, FactoryDesign.glassLineStrong).factoryLine(.bottom, FactoryDesign.glassLineStrong)
            if let status = session.autopilot.status {
                Group {
                    if session.autopilot.isOn { FactoryProgress(text: status) } else { Text(status).factoryCaption() }
                }
                .accessibilityIdentifier(HarnessAccessibilityID.fileChangeAutopilotStatus)
            }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 22) {
            ForEach(FileChangePresentationMode.allCases) { mode in
                Button(mode.rawValue) { session.presentationMode = mode }
                    .buttonStyle(.factoryMode(isSelected: session.presentationMode == mode))
                    .accessibilityAddTraits(session.presentationMode == mode ? .isSelected : [])
            }
        }
        .disabled(session.proposal == nil)
    }

    @ViewBuilder
    private var editorOrDiff: some View {
        if session.presentationMode == .diff, let proposal = session.proposal {
            FileDiffPreview(proposal: proposal)
        } else {
            TextEditor(
                text: Binding(
                    get: { session.proposedContent },
                    set: { session.updateProposedContent($0) }
                )
            )
            .font(.system(size: 12, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(7)
            .overlay(Rectangle().stroke(FactoryDesign.glassLineStrong))
            .disabled(session.isBusy || session.isApplied)
        }
    }

    private var footer: some View {
        HStack(spacing: 20) {
            if session.isApplied {
                Button(session.validation.report?.succeeded == false ? "検証失敗を元に戻す" : "元に戻す", action: revert)
                    .disabled(session.isBusy)
            } else {
                Button("編集案をリセット") { session.resetProposal() }
                    .disabled(session.isBusy || !session.canReview)
            }
            Spacer(minLength: 0)
            if session.isApplying { Text("保存しています").factoryCaption() }
            Button("差分を確認") { Task { await session.prepareReview() } }
                .disabled(!session.canReview)
            Button(session.isCreatingNewFile ? "このファイルを作成" : "この変更を適用") { isConfirmingApply = true }
                .buttonStyle(.factoryBox)
                .disabled(session.proposal == nil || session.isBusy || session.isApplied)
        }
    }

    private func revert() {
        Task {
            guard let reverted = await session.revertAppliedProposal() else { return }
            onReverted(reverted)
            if let progress = session.repairProgress { onRepairProgress(progress) }
            if let plan = session.artifactPlan { onArtifactProgress(plan) }
        }
    }

    private func retryValidation() {
        session.startPostEditValidation(
            automatically: false,
            onStart: onValidationStarted,
            onComplete: onValidation
        )
    }
}
