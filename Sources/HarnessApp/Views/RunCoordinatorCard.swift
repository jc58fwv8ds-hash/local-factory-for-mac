import HarnessCore
import SwiftUI

struct RunCoordinatorCard: View {
    @Bindable var store: WorkspaceStore
    let onBegin: () -> Void
    let onContinue: () -> Void
    let onValidate: () -> Void

    private var state: RunCoordinatorState { store.project.runCoordinator }

    private var currentItem: WorkItem? {
        guard let id = state.currentWorkItemID else { return nil }
        return store.project.workItems.first { $0.id == id }
    }

    var body: some View {
        InspectorSection(title: "Run", state: "\(state.approvedCycleCount)項目") {
            Text(state.phase.displayName).font(.harness(size: 12.5)).foregroundStyle(FactoryDesign.rowText)
            if let currentItem { Text(currentItem.title).factoryCaption().lineLimit(2) }
            Text("サイクル \(state.cycleCountSinceConfirmation) / \(state.maximumCycles)").factoryCaption()
            if let guidance { Text(guidance).factoryCaption() }
            FactoryLinks {
                Button(primaryTitle, action: performPrimaryAction)
                    .buttonStyle(.factoryLink(.white))
                    .accessibilityIdentifier(HarnessAccessibilityID.runCoordinatorPrimary)
                if canPause {
                    Button("一時停止") { store.pauseRunCoordinator() }
                        .accessibilityIdentifier(HarnessAccessibilityID.runCoordinatorPause)
                }
            }
        }
    }

    private var primaryTitle: String {
        switch state.phase {
        case .inactive, .readyForNextItem: "次の1項目を始める"
        case .awaitingChange: "変更を続ける"
        case .awaitingValidation: "変更を検証"
        case .awaitingRepair: "修正を続ける"
        case .awaitingReview: "この項目を完了にする"
        case .readyForFinalValidation: "全体を最終検証"
        case .paused, .blocked: "内容を確認して再開"
        }
    }

    private var canPause: Bool {
        state.phase == .awaitingChange || state.phase == .awaitingRepair
    }

    private var guidance: String? {
        switch state.phase {
        case .awaitingValidation:
            "保存した変更を、固定されたビルドとテストで確認してから次へ進みます。"
        case .awaitingRepair:
            "直前の検証は未合格です。修正ガイドに沿って、原因を1件ずつ直してください。"
        case .awaitingReview: "検証は成功しています。変更内容を確認してから完了にしてください。"
        case .readyForFinalValidation: "すべての制作項目を確認しました。最後に全体を検証します。"
        case .blocked where state.stopReason == .repeatedFailure:
            RunCoordinatorBlocker.repeatedFailure.guidance
        case .blocked: RunCoordinatorBlocker.workItemUnavailable.guidance
        case .paused where state.stopReason == .iterationLimit:
            RunCoordinatorBlocker.iterationLimit.guidance
        case .paused: "現在の項目を残したまま停止しています。"
        default: nil
        }
    }

    private func performPrimaryAction() {
        switch state.phase {
        case .inactive, .readyForNextItem: onBegin()
        case .awaitingChange, .awaitingRepair, .paused, .blocked: onContinue()
        case .awaitingValidation, .readyForFinalValidation: onValidate()
        case .awaitingReview: store.approveCurrentRunItem()
        }
    }
}
