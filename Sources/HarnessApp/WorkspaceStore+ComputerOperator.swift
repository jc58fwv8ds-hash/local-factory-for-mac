import Foundation
import HarnessCore

extension WorkspaceStore {
    @discardableResult
    func handoffPrimaryInstructionToComputerOperator(
        _ submittedInstruction: String
    ) -> Bool {
        guard let record = library.selectedRecord else {
            presentNotice("Local Factoryでプロジェクトを選択してください", kind: .information)
            return false
        }
        guard (record.project.selectedModel ?? WorkspaceStore.automaticModel) != nil else {
            presentNotice("操作案を作るAIモデルを先に選択してください", kind: .information)
            isShowingModelManager = true
            return false
        }
        guard allowInteraction(.prepareComputerOperation) else { return false }

        replySuggestions.cancel()
        isShowingComputerOperator = true
        computerOperator.instruction = submittedInstruction
        computerOperator.makePlan(
            project: record.project,
            rootPath: record.sourceLocation
        )
        presentNotice(
            "テストや検索をComputer Operatorへ引き継ぎました",
            kind: .information
        )
        return true
    }
}
