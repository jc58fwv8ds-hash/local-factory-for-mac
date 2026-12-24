import AppKit
import Foundation
import HarnessCore
import HarnessWire

/// What can be done with a work. Making and changing go through the same request as in a chat
/// (`submitPurposeInstruction`, with its checks and its consent question); the App only chooses the chat and the picture.
extension WorksModel {
    /// Whether a request could go now. A running job reads and writes the selected chat, so nothing here may select
    /// another one before it is done.
    func isBusy(_ store: WorkspaceStore) -> Bool { store.imageChanges.values.contains(where: \.isRunning) }

    /// A new work in a chat of its own, because a request in a chat that already has one is a change to it.
    @discardableResult
    func make(_ text: String, isVideo: Bool, picture: URL? = nil, from source: Work? = nil, in store: WorkspaceStore) -> Bool {
        guard canStart(store), enterChat(store) else { return false }
        if store.library.selectedRecord?.effectiveKind != .chat || !store.project.conversation.isEmpty { store.startNewChat() }
        guard store.library.selectedRecord?.effectiveKind == .chat, store.project.conversation.isEmpty else { return false }
        let name = WorkCatalog.title(of: text)
        if !name.isEmpty { store.library.updateSelectedProject { $0.name = name } }
        send(text, isVideo: isVideo, picture: picture, parent: source, in: store)
        return true
    }

    /// 「01 への指示」: the result hangs from that work; the work itself stays as it is.
    @discardableResult
    func instruct(_ work: Work, _ text: String, in store: WorkspaceStore) -> Bool {
        guard canStart(store), canInstruct(work, in: store), enterChat(store) else { return false }
        store.library.select(work.projectID)
        let contents = store.project.conversation.map(\.content)
        // The generator already changes the chat's last picture, with its prompt and seed; the picture is only attached
        // when the request is about another one.
        let isLast = GeneratedMedia.workingPicture(for: text, in: contents)?.path == work.file?.path
        send(text, isVideo: work.isVideo, picture: work.isVideo || isLast ? nil : work.file, parent: work, in: store)
        return true
    }

    /// Pictures can always be attached. A video cannot, so only the chat's last one can be changed, and only in a chat
    /// without pictures (there the generator starts from the picture).
    func canInstruct(_ work: Work, in store: WorkspaceStore) -> Bool {
        guard work.state == .ready, let file = work.file else { return false }
        guard work.isVideo else { return true }
        let contents = store.library.activeRecords.first { $0.id == work.projectID }?.project.conversation.map(\.content) ?? []
        return GeneratedMedia.lastFile(.video, in: contents)?.path == file.path && GeneratedMedia.lastFile(.image, in: contents) == nil
    }

    /// Records a file `WorkVoiceOver` made itself (not asked of a model) as a new work hanging from `work`, the same
    /// way `instruct` would hang one — a request message, then the App's own finished note naming the file, so
    /// `WorkCatalog.works` reads it back the same way (2026-12-24, GUI parity G1「音声付け」).
    /// `askID` must be the id used to name `file` (`WorkCatalog` matches a note's file to its asking message by the
    /// file name's first 8 characters); false (and nothing changed) when that does not hold.
    @discardableResult
    func attachVoiced(_ file: URL, askID: UUID, text: String, derivedFrom work: Work, in store: WorkspaceStore) -> Bool {
        guard file.lastPathComponent.uppercased().hasPrefix(askID.uuidString.prefix(8)) else { return false }
        store.library.select(work.projectID)
        store.library.updateSelectedProject {
            $0.conversation.append(ConversationMessage(id: askID, role: .user, content: "「\(work.number) \(work.title)」に声を付ける: \(text)"))
        }
        store.appendAssistantNote("動画ができました(声付け)。保存先: \(file.path)")
        links[askID] = work.id
        let saved = links.reduce(into: [String: String]()) { $0[$1.key.uuidString] = $1.value.uuidString }
        try? FileManager.default.createDirectory(at: linksFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: linksFile, options: .atomic)
        recheck()
        return true
    }

    /// The same request again, as a further work; for a failed one, in its place.
    func repeatRequest(_ work: Work, in store: WorkspaceStore) {
        guard canStart(store), enterChat(store) else { return }
        store.library.select(work.projectID)
        if work.file == nil { discard(work, in: store) }
        let source = self.work(work.sourceID)?.file
        let parent = work.file == nil ? work.parentID.flatMap(self.work) : work
        send(work.instruction, isVideo: work.isVideo, picture: source, parent: parent, in: store)
    }

    func stop(_ work: Work, in store: WorkspaceStore) {
        if let change = store.imageChanges[work.id] { store.stopImage(change) }
    }

    func reveal(_ works: [Work]) {
        let files = works.compactMap(\.file).filter(GeneratedMedia.exists)
        if !files.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(files) }
    }

    /// The files go to the Mac's own bin, from where they can be put back; the notes leave the conversations.
    func delete(_ works: [Work], in store: WorkspaceStore) {
        var failed = 0
        for work in works where !work.isRunning {
            if let file = work.file, GeneratedMedia.exists(file) {
                do { try FileManager.default.trashItem(at: file, resultingItemURL: nil) } catch { failed += 1; continue }
                for extra in [file.appendingPathExtension("json"), GeneratedMedia.stepsFolder(of: file)]
                where GeneratedMedia.exists(extra) { try? FileManager.default.trashItem(at: extra, resultingItemURL: nil) }
            }
            discard(work, in: store)
        }
        marked = []
        store.persist()
        if failed > 0 { store.presentNotice("\(failed) 件はゴミ箱へ移せませんでした。記録は残しています。", kind: .error) }
    }

    /// 記録を削除: only the note goes.
    func forget(_ work: Work, in store: WorkspaceStore) {
        discard(work, in: store)
        store.persist()
    }

    /// 再リンク: the note names the file's new place.
    func relink(_ work: Work, to file: URL, in store: WorkspaceStore) {
        guard let noteID = work.noteID, let old = work.file else { return }
        for record in store.library.activeRecords where record.project.conversation.contains(where: { $0.id == noteID }) {
            store.library.updateProject(record.id) { project in
                guard let index = project.conversation.firstIndex(where: { $0.id == noteID }) else { return }
                project.conversation[index].content = project.conversation[index].content.replacingOccurrences(of: old.path, with: file.path)
            }
        }
        store.persist()
        facts.forget(file)
        recheck()
    }

    func consentGiven(_ pending: PendingConsent, in store: WorkspaceStore) {
        store.consentGiven(pending)
        if let waitingLink { record(waitingLink.text, parent: waitingLink.parent, in: store) }
        waitingLink = nil
    }

    /// PROJECTS leads back to the code projects when it was this model that went over to the chats.
    func returnToMode(in store: WorkspaceStore) {
        if let leftMode, store.workspaceMode != leftMode { store.switchMode(leftMode) }
        leftMode = nil
    }

    // MARK: - Steps

    private func canStart(_ store: WorkspaceStore) -> Bool {
        guard isBusy(store) else { return true }
        store.presentNotice("前の生成が終わってから指示してください。", kind: .information)
        return false
    }

    private func enterChat(_ store: WorkspaceStore) -> Bool {
        let section = store.selectedSection
        if store.workspaceMode != .chat {
            store.switchMode(.chat)
            if store.workspaceMode == .chat { leftMode = .code }
        }
        store.selectedSection = section
        return store.workspaceMode == .chat
    }

    private func send(_ text: String, isVideo: Bool, picture: URL?, parent: Work?, in store: WorkspaceStore) {
        store.selectedSection = isVideo ? .film : .images
        store.composerPurpose = isVideo ? .video : .image
        store.visualAttachments.clear()
        if let picture { store.importVisualFiles([picture], source: .filePicker) }
        Task {
            while store.visualAttachments.isImporting { try? await Task.sleep(for: .milliseconds(40)) }
            if picture != nil, store.visualAttachments.items.isEmpty {
                store.presentNotice(store.visualAttachments.errorMessage ?? "元の画像を読めませんでした。", kind: .error)
                return
            }
            store.instruction = text
            waitingLink = parent.map { (text, $0.id) }
            _ = store.submitPurposeInstruction()
            if store.pendingConsent != nil { return }
            if let waitingLink { record(waitingLink.text, parent: waitingLink.parent, in: store) }
            waitingLink = nil
        }
    }

    private func record(_ text: String, parent: UUID, in store: WorkspaceStore) {
        guard let asked = store.project.conversation.last(where: { $0.role == .user && $0.content == text }),
              store.imageChanges[asked.id] != nil else { return }
        links[asked.id] = parent
        let saved = links.reduce(into: [String: String]()) { $0[$1.key.uuidString] = $1.value.uuidString }
        do {
            try FileManager.default.createDirectory(at: linksFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: linksFile, options: .atomic)
        } catch {
            store.presentNotice("派生元の記録を保存できませんでした：\(error.localizedDescription)", kind: .error)
        }
        recheck()
    }

    private func discard(_ work: Work, in store: WorkspaceStore) {
        store.imageChanges[work.id] = nil
        guard let noteID = work.noteID else { return }
        for record in store.library.activeRecords where record.project.conversation.contains(where: { $0.id == noteID }) {
            store.library.updateProject(record.id) { $0.conversation.removeAll { $0.id == noteID } }
        }
    }
}
