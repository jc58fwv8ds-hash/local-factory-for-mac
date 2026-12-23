import HarnessCore
import SwiftUI

struct GitRestorePointsView: View {
    @Environment(\.dismiss) private var dismiss
    let checkpoints: [GitFileCheckpoint]
    let provider: any GitCheckpointing
    let onRestored: (GitFileCheckpoint) -> Void
    @State private var pendingCheckpoint: GitFileCheckpoint?
    @State private var restoringCheckpointID: UUID?
    @State private var errorMessage: String?
    @State private var isConfirmingRestoreAll = false
    @State private var isRestoringAll = false

    var body: some View {
        FactorySheet(eyebrow: "Git — Restore points", title: "復元ポイント",
                     sub: "Local Factory が保存前に保持したファイル内容です。", onClose: { dismiss() }) {
            if let errorMessage {
                FactoryAttention(title: "元に戻せませんでした", lines: [errorMessage], isFailure: true).padding(.top, 20)
            }
            FactoryEntry(label: "Points — \(checkpoints.count) 件", isLast: true) {
                ForEach(checkpoints) { checkpointRow($0) }
            }
        } footer: {
            Spacer(minLength: 0)
            if isRestoringAll {
                Text("戻しています").factoryCaption()
            } else {
                Button("すべて元に戻す") { isConfirmingRestoreAll = true }
                    .buttonStyle(.factoryBox)
                    .disabled(checkpoints.isEmpty || restoringCheckpointID != nil)
            }
        }
        .frame(minWidth: 620, minHeight: 460)
        .confirmationDialog(
            "この復元ポイントへ戻しますか？",
            isPresented: confirmationBinding,
            titleVisibility: .visible
        ) {
            Button("内容を確認して復元") {
                guard let checkpoint = pendingCheckpoint else { return }
                Task { await restore(checkpoint) }
            }
            Button("キャンセル", role: .cancel) { pendingCheckpoint = nil }
        } message: {
            if let checkpoint = pendingCheckpoint {
                Text("現在の内容が保存直後と一致する場合だけ、\(checkpoint.relativePath)を元へ戻します。")
            }
        }
        .confirmationDialog(
            "すべての復元ポイントへ戻しますか？",
            isPresented: $isConfirmingRestoreAll,
            titleVisibility: .visible
        ) {
            Button("すべて元に戻す", role: .destructive) {
                Task { await restoreAll() }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この一覧にある\(checkpoints.count)件の変更を、新しい順に保存前の内容へ戻します。")
        }
    }

    private func checkpointRow(_ checkpoint: GitFileCheckpoint) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text(checkpoint.relativePath)
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    .lineLimit(1).truncationMode(.middle)
                (Text(checkpoint.createdAt, style: .relative) + Text(" 前 ／ \(checkpoint.shortObjectID)")).factoryCaption()
            }
            Spacer(minLength: 0)
            if restoringCheckpointID == checkpoint.id {
                Text("戻しています").factoryCaption()
            } else {
                Button("復元") { pendingCheckpoint = checkpoint }
                    .disabled(restoringCheckpointID != nil || isRestoringAll)
            }
        }
        .padding(.vertical, 9)
        .factoryLine(.bottom)
    }

    private func restore(_ checkpoint: GitFileCheckpoint) async {
        pendingCheckpoint = nil
        restoringCheckpointID = checkpoint.id
        errorMessage = nil
        do {
            _ = try await provider.restore(checkpoint)
            await provider.discard(checkpoint)
            onRestored(checkpoint)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        restoringCheckpointID = nil
    }

    /// Restores every listed checkpoint, newest first (the order new checkpoints are inserted, so a file touched more
    /// than once is always restored from its latest save backward).
    private func restoreAll() async {
        isRestoringAll = true
        errorMessage = nil
        var restoredCount = 0
        for checkpoint in checkpoints {
            do {
                _ = try await provider.restore(checkpoint)
                await provider.discard(checkpoint)
                onRestored(checkpoint)
                restoredCount += 1
            } catch {
                errorMessage = "\(restoredCount)件を元に戻した後、\(checkpoint.relativePath)で止まりました：\(error.localizedDescription)"
                isRestoringAll = false
                return
            }
        }
        isRestoringAll = false
        dismiss()
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingCheckpoint != nil },
            set: { if !$0 { pendingCheckpoint = nil } }
        )
    }
}
