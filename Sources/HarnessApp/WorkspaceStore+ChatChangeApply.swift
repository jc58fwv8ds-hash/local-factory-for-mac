import Foundation
import HarnessCore

/// Applying, reverting and discarding chat code changes (split from WorkspaceStore+ChatChange.swift
/// to stay within the architecture line limit).
extension WorkspaceStore {
    func applyChatChange(_ change: ChatChange) async {
        guard change.status == .ready, !change.isApplying,
              let record = library.selectedRecord, let root = record.sourceLocation else { return }
        change.isApplying = true
        defer { change.isApplying = false }
        change.applied = []
        do {
            for proposal in change.proposals {
                let checkpoint = try? await gitCheckpointProvider.create(rootPath: root, proposal: proposal)
                do {
                    try await fileEditor.apply(rootPath: root, proposal: proposal)
                } catch {
                    if let checkpoint { await gitCheckpointProvider.discard(checkpoint) }
                    throw error
                }
                change.applied.append((proposal, checkpoint))
                // 他の復元ポイント(おまかせ・連続制作)と同じ一覧・一括巻き戻しに乗せる(2026-12-10本人決定、項目6)。
                recordAppliedFileChange(AppliedFileChange(proposal: proposal, checkpoint: checkpoint), projectID: record.id)
            }
            change.status = .applied
            appendAssistantNote("適用しました(\(change.proposals.count) ファイル)。取り消すときはカードの「取り消す」を押してください。")
        } catch {
            let stuck = await revertApplied(change, root: root, projectID: record.id)
            if stuck.isEmpty {
                presentNotice("適用できませんでした。変更は元に戻しました: \(error.localizedDescription)", kind: .information)
            } else {
                // Never "元に戻しました" while a file is still changed: the card stays applied so 取り消す can retry them.
                change.status = .applied
                appendAssistantNote("適用できませんでした(\(error.localizedDescription))。次のファイルは元に戻せず、修正後のままです: "
                    + stuck.joined(separator: "、") + "。カードの「取り消す」でもう一度戻すか、ファイルを確かめてください。")
            }
        }
    }

    func revertChatChange(_ change: ChatChange) async {
        guard change.status == .applied, let record = library.selectedRecord, let root = record.sourceLocation else { return }
        let stuck = await revertApplied(change, root: root, projectID: record.id)
        guard stuck.isEmpty else {
            appendAssistantNote("一部を元に戻せませんでした。次のファイルは修正後のままです: " + stuck.joined(separator: "、")
                + "。もう一度「取り消す」を押すと、残りだけを戻します。")
            return
        }
        change.status = .ready
        appendAssistantNote("取り消しました。プロジェクトは修正前の状態です。")
    }

    func discardChatChange(_ change: ChatChange) {
        // Once the automatic apply (item 6) has claimed the change, it is not cancellation-aware and would finish
        // and overwrite `.discarded` with `.applied` moments later; `取り消す` (revertChatChange) is the way back
        // once it settles, so a discard arriving in that narrow window is simply not honored.
        guard !change.isApplying, change.status == .ready || change.status == .running || change.status == .asking
        else { return }
        change.task?.cancel()
        change.status = .discarded
    }

    /// Reverts the applied files in reverse order. Returns the files that could not be reverted ("path(理由)"); those stay in
    /// `change.applied` with their checkpoints, so a later 取り消す retries exactly them.
    private func revertApplied(_ change: ChatChange, root: String, projectID: UUID) async -> [String] {
        var stuck: [(FileChangeProposal, GitFileCheckpoint?)] = [], reasons: [String] = []
        for (proposal, checkpoint) in change.applied.reversed() {
            do {
                try await fileEditor.revert(rootPath: root, proposal: proposal)
                if let checkpoint { await gitCheckpointProvider.discard(checkpoint) }
                recordRevertedFileChange(AppliedFileChange(proposal: proposal, checkpoint: checkpoint), projectID: projectID)
            } catch {
                stuck.insert((proposal, checkpoint), at: 0)
                reasons.append("\(proposal.relativePath)(\(error.localizedDescription))")
            }
        }
        change.applied = stuck
        return reasons
    }
}
