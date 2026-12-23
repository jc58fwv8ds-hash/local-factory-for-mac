import HarnessCore
import SwiftUI

struct WorkPlanReplanView: View {
    @State private var session: WorkPlanReplanSession
    @State private var isConfirmingAdoption = false
    let project: @MainActor () -> HarnessProject?
    let report: ProjectValidationReport
    let analysis: BuildFailureAnalysis?
    let onApply: (WorkPlanReplanProposal) -> Bool

    init(
        model: ModelSelection?,
        inference: any ModelInferenceProvider,
        project: @escaping @MainActor () -> HarnessProject?,
        report: ProjectValidationReport,
        analysis: BuildFailureAnalysis?,
        onApply: @escaping (WorkPlanReplanProposal) -> Bool
    ) {
        _session = State(
            initialValue: WorkPlanReplanSession(model: model, inference: inference)
        )
        self.project = project
        self.report = report
        self.analysis = analysis
        self.onApply = onApply
    }

    var body: some View {
        FactoryEntry(label: "Replan — 制作計画の見直し", spacing: 12) {
            Text("検査結果を短く整理し、既存の完成条件を変えずに順序と不足項目を提案します。採用するまで計画は変わりません。").factoryBody(dim: true)

            if session.isGenerating {
                HStack(spacing: 18) {
                    FactoryProgress(text: "ローカルAIが小さな確認単位へ整理しています")
                    Spacer(minLength: 0)
                    Button("停止") { session.stop() }
                        .accessibilityIdentifier(HarnessAccessibilityID.workPlanReplanStop)
                }
            } else if let proposal = session.proposal {
                proposalContent(proposal)
            } else {
                FactoryLinks {
                    Button("見直し案を作る") {
                        guard let current = project() else { return }
                        session.generate(project: current, report: report, analysis: analysis)
                    }
                    .disabled(!session.canGenerate || project() == nil)
                    .accessibilityIdentifier(HarnessAccessibilityID.workPlanReplanGenerate)
                }
                if !session.canGenerate {
                    Text("先にこのプロジェクトへローカルAIモデルを接続してください。").factoryCaption()
                }
            }

            if let error = session.errorMessage {
                FactoryAttention(title: "見直し案を作れませんでした", lines: [error], isFailure: true)
            }
        }
        .onDisappear { session.stop() }
        .confirmationDialog(
            "この見直し案を制作計画へ反映しますか？",
            isPresented: $isConfirmingAdoption,
            titleVisibility: .visible
        ) {
            Button("確認して採用") { adoptProposal() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("既存の完成条件は保ち、表示した順序と追加項目だけを反映します。検証結果は更新後に取り直します。")
        }
    }

    private func proposalContent(_ proposal: WorkPlanReplanProposal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(proposal.summary).factoryBody()
            if !proposal.uncertainties.isEmpty {
                FactoryAttention(title: "まだ確かでない点", lines: proposal.uncertainties)
            }
            VStack(spacing: 0) {
                ForEach(Array(proposal.items.enumerated()), id: \.element.id) { index, item in
                    FactoryIndexLine(number: String(format: "%02d", index + 1),
                                     title: item.detail.isEmpty ? item.title : "\(item.title)\n\(item.detail)",
                                     state: item.isNew ? "追加" : "", tone: item.isNew ? .now : .normal)
                }
            }
            Text("AI案は未検証です。採用後もビルドとテストの合格が必要です。").factoryCaption()
            HStack(spacing: 18) {
                Button("この案を採用") { isConfirmingAdoption = true }
                    .buttonStyle(.factoryBox)
                    .accessibilityIdentifier(HarnessAccessibilityID.workPlanReplanAdopt)
                FactoryTextLink(title: "破棄", isDim: true) { session.discard() }
                    .accessibilityIdentifier(HarnessAccessibilityID.workPlanReplanDiscard)
            }
        }
    }

    private func adoptProposal() {
        guard let proposal = session.proposal else { return }
        if onApply(proposal) {
            session.discard()
        }
    }
}
