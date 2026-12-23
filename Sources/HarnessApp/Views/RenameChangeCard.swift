import HarnessCore
import SwiftUI

/// The entry under a rename request: the rule in words, the before → after table, problems, and apply / discard / undo.
struct RenameChangeCard: View {
    let change: RenameChange
    @Bindable var store: WorkspaceStore
    private let shownRows = 30

    var body: some View {
        FactoryEntry(label: "Factory — 名前の一括変更", note: "\(change.folder.lastPathComponent) ／ \(statusWord)") {
            VStack(alignment: .leading, spacing: 10) {
                switch change.status {
                case .running:
                    FactoryProgress(text: "名前の付け方を考えています。ファイルはまだ変更していません")
                case .failed(let message):
                    FactoryAttention(title: "作れませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("この変更案は使いません。").factoryBody(dim: true)
                case .ready, .applied:
                    if let plan = change.plan { table(plan) }
                    FactoryLinks {
                        if change.status == .ready {
                            Button("適用する") { store.applyRenameChange(change) }
                                .buttonStyle(.factoryBox).padding(.trailing, 6)
                                .disabled(change.plan?.canApply != true)
                            Button("やめる") { store.discardRenameChange(change) }
                        } else {
                            Button("取り消す") { store.revertRenameChange(change) }
                        }
                    }
                }
            }
        }
    }

    private var statusWord: String {
        switch change.status {
        case .running: "作業中"
        case .ready: change.plan?.canApply == true ? "下見・未適用" : "このままでは適用できません"
        case .applied: "適用済み"
        case .failed: "作れませんでした"
        case .discarded: "取りやめ"
        }
    }

    @ViewBuilder private func table(_ plan: RenamePlan) -> some View {
        Text("対象 \(plan.matched) 件のうち、名前が変わるのは \(plan.items.count) 件").factoryBody(dim: true)
        VStack(spacing: 0) {
            ForEach(Array(plan.items.prefix(shownRows).enumerated()), id: \.offset) { _, item in
                FactoryChangeLine(before: item.from, after: item.to)
            }
        }
        .factoryLine(.top)
        if plan.items.count > shownRows { Text("ほか \(plan.items.count - shownRows) 件").factoryCaption() }
        if !plan.problems.isEmpty {
            FactoryAttention(title: "このままでは適用できません", lines: plan.problems, isFailure: true)
        }
    }
}
