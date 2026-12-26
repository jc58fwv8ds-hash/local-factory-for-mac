import Foundation
import HarnessCore

extension WorkspaceStore {
    var project: HarnessProject { library.selectedRecord?.project ?? .starter }

    var hasSelectedProject: Bool { library.selectedRecord != nil }

    var isGenerating: Bool { generationPhase != .idle }

    var isGeneratingSelectedProject: Bool {
        generationPhase == .generating && generationProjectID == library.selectedRecord?.id
    }

    var activeApprovalQueue: AgentApprovalQueue? {
        guard let queue = pendingApprovalQueue,
              let projectID = pendingApprovalProjectID,
              projectID == library.selectedRecord?.id else { return nil }
        return queue
    }

    func resolveApproval(id: UUID) {
        pendingApprovalQueue?.resolve(id: id)
        pendingApprovalQueue = nil
        pendingApprovalProjectID = nil
    }

    var appleAppSources: [AppleAppSource] {
        library.activeRecords.compactMap { record in
            guard let rootPath = record.sourceLocation else { return nil }
            return AppleAppSource(
                projectID: record.id,
                projectName: record.project.name,
                rootPath: rootPath
            )
        }
    }

    var generationStatusMessage: String {
        switch generationPhase {
        case .idle: ""
        case .preparingSource: "接続したソースを読み取っています…"
        case .generating: "モデルが回答を作っています…"
        case .revisingResponse: "返答の条件を1回だけ確認し直しています…"
        }
    }

    func isInspectingSource(for id: UUID) -> Bool {
        inspectingSourceProjectIDs.contains(id)
    }

    func sourceChangeSummary(for id: UUID) -> SourceChangeSummary? {
        sourceChangeSummaries[id]
    }

    func persist(successMessage: String? = nil) {
        do {
            try repository.saveLibrary(library)
            if let successMessage {
                presentNotice(successMessage, kind: .success)
            }
        } catch {
            presentNotice("保存できませんでした：\(error.localizedDescription)", kind: .error)
        }
    }

    func dismissNotice() {
        noticeDismissTask?.cancel()
        notice = nil
    }

    func presentNotice(_ message: String, kind: WorkspaceNotice.Kind) {
        noticeDismissTask?.cancel()
        let nextNotice = WorkspaceNotice(message: message, kind: kind)
        notice = nextNotice
        noticeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, self?.notice?.id == nextNotice.id else { return }
            self?.notice = nil
        }
    }

    // Was `private`: called from WorkspaceStore.swift's own init/setup, which moved to this file's sibling and needs
    // this across the file boundary a `private` (file-scoped) method cannot cross. Still never called outside WorkspaceStore.
    func recordComputerOperation(
        _ result: ComputerOperationResult,
        projectID: UUID
    ) {
        let state = result.wasSkipped ? "スキップ" : (result.succeeded ? "成功" : "失敗")
        let detail: String
        if result.wasSkipped {
            detail = result.message
        } else {
            switch result.step.kind {
            case .projectValidation:
                detail = result.message
            case .webSearch:
                detail = result.message.contains("公開検索結果を")
                    ? "公開検索結果だけを選別して読み取りました"
                    : "確認済みの検索語で既定ブラウザを開きました"
            case .inspectApplication:
                detail = "指定した実行中アプリの画面情報を読み取りました"
            case .pressButton:
                detail = "確認済みの開発用ボタンを1回操作しました"
            }
        }
        library.updateProject(projectID) { project in
            if result.step.kind == .projectValidation,
               result.succeeded,
               !result.wasSkipped {
                project.currentActivity = "Xcodeのビルドとテストに合格しました"
            }
            project.activity.insert(
                ActivityEvent(
                    title: "Computer Operator: \(result.step.kind.displayName) \(state)",
                    detail: detail,
                    kind: result.wasSkipped
                        ? .information
                        : (result.succeeded ? .verification : .warning)
                ),
                at: 0
            )
        }
        persist()
    }
}
