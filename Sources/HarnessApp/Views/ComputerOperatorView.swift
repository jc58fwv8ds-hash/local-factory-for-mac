import HarnessCore
import SwiftUI

/// The planned operation and the one that goes step by step, as entries of the Agents screen. The plan is what gets
/// approved: nothing of it runs before 承認して実行.
struct ComputerOperatorView: View {
    @Bindable var store: WorkspaceStore

    var session: ComputerOperatorSession { store.computerOperator }

    var body: some View {
        if session.isBusy { working }
        if let notice = session.recoveryNotice { recovery(notice) }
        if let plan = session.plan { planEntry(plan) }
        if !session.results.isEmpty { results }
        if let summary = session.resultSummary { summaryEntry(summary) }
        if let error = session.errorMessage {
            FactoryAttention(title: "操作計画は進められませんでした", lines: [error], isFailure: true).padding(.vertical, 20)
        }
        stepByStep
    }

    private var working: some View {
        FactoryEntry(label: "操作計画 — Working", spacing: 10) {
            Text(session.instruction).factoryBody()
            FactorySteps(steps: [(name: "計画を作る", isReached: true), (name: "実行する", isReached: session.isRunning || session.isSummarizing),
                                 (name: "結果をまとめる", isReached: session.isSummarizing)],
                         note: session.isRunning ? "Step \(session.nextStepIndex + 1)" : nil)
            FactoryLinks { Button("止める") { session.stop() } }
        }
    }

    private func recovery(_ notice: String) -> some View {
        FactoryEntry(label: "前回の操作", spacing: 10) {
            Text(notice).factoryBody()
            if session.uncertainStepIndex != nil {
                FactoryLinks {
                    Button("この手順をもう一度行う") { session.resolveUncertainStep(retry: true) }
                    Button("この手順は飛ばす") { session.resolveUncertainStep(retry: false) }
                }
            }
        }
    }

    private func planEntry(_ plan: ComputerOperationPlan) -> some View {
        let isWaiting = !session.isBusy && session.remainingStepCount > 0
        return FactoryEntry(label: isWaiting ? "Approval — 承認待ち" : "操作計画 — Plan", spacing: 10) {
            Text(plan.summary).factoryBody()
            VStack(spacing: 0) {
                ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                    FactoryIndexLine(number: String(format: "%02d", index + 1), title: "\(step.kind.displayName) — \(step.detail)",
                                     state: state(of: index), tone: tone(of: index))
                }
            }
            if isWaiting {
                Text("検索語は Google へ送られ、ボタン操作は表示された対象だけに 1 回実行されます。削除・購入・公開・文字入力は対象外です。")
                    .factoryBody(dim: true)
                HStack(spacing: 18) {
                    Button("承認して残り \(session.remainingStepCount) 手順を実行") { store.executeComputerOperatorPlan() }
                        .buttonStyle(.factoryBox)
                        .disabled(!session.canRun || store.interactionBlocker(for: .executeComputerOperation) != nil)
                        .accessibilityIdentifier(HarnessAccessibilityID.computerOperatorRun)
                    Button("計画を作り直す") {
                        session.reset()
                        store.makeComputerOperatorPlan()
                    }
                    .disabled(store.interactionBlocker(for: .prepareComputerOperation) != nil)
                    .accessibilityIdentifier(HarnessAccessibilityID.computerOperatorPlan)
                    Button("差し戻し") { session.reset() }
                }
                .padding(.top, 6)
            } else if !session.isBusy {
                FactoryLinks { Button("閉じる") { session.reset() } }
            }
        }
    }

    private func state(of index: Int) -> String {
        if session.skippedStepIndexes.contains(index) { return "Skip" }
        if index < session.nextStepIndex { return "Done" }
        return session.isRunning && index == session.nextStepIndex ? "Now" : "Next"
    }

    private func tone(of index: Int) -> FactoryIndexLine.Tone {
        if index < session.nextStepIndex { return .done }
        return session.isRunning && index == session.nextStepIndex ? .now : .normal
    }

    private var results: some View {
        FactoryEntry(label: "操作計画 — Log", spacing: 10) {
            ForEach(session.results) { result in
                VStack(alignment: .leading, spacing: 6) {
                    FactoryIndexLine(title: result.step.kind.displayName, state: result.wasSkipped ? "Skip" : result.succeeded ? "Done" : "Failed")
                    Text(result.message).font(.system(size: 11, design: .monospaced)).lineSpacing(4)
                        .foregroundStyle(FactoryDesign.caption).textSelection(.enabled).lineLimit(12)
                }
            }
        }
    }

    private func summaryEntry(_ summary: String) -> some View {
        FactoryEntry(label: "Factory", spacing: 10) {
            ExplainedResponseText(text: summary, model: store.project.selectedModel, service: store.termExplanationService,
                                  isSuspended: store.isGenerating || session.isBusy, style: .body)
                .id(store.project.id)
        }
    }
}
