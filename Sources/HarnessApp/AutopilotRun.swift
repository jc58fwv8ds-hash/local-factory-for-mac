import Foundation
import HarnessCore

/// What a project is being built from, kept until its run has ended by itself (2026-12-24: the app ended while a run was
/// writing. It came back without a word about it, and 「続けて」 planned the whole request again over what was written).
struct AutopilotRun: Codable, Equatable {
    var text: String
    /// The chat it was asked for in.
    var chatID: UUID?
    /// Pictures that came with it and are not read yet: they go with the app.
    var pictures = 0
    var planID: UUID?
    /// The files of the plan once every one of them is saved: the check and its repairs are left.
    var written: [String]?
    /// The person was told that it stopped.
    var isTold = false
}

/// What is left of a stopped run.
enum AutopilotRest: Equatable {
    case files(ArtifactCreationPlan), check([String])
}

extension AutopilotRequests {
    private static func runKey(_ projectID: UUID) -> String { "harness.autopilot.run.\(projectID.uuidString)" }

    func run(projectID: UUID) -> AutopilotRun? {
        store.data(forKey: Self.runKey(projectID)).flatMap { try? JSONDecoder().decode(AutopilotRun.self, from: $0) }
    }

    /// The same words once more after a stop are the same run: its plan is kept.
    func startsRun(_ text: String, chatID: UUID?, pictures: Int = 0, projectID: UUID) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var run = AutopilotRun(text: text, chatID: chatID, pictures: pictures)
        if pictures == 0, let stopped = self.run(projectID: projectID), stopped.text == text {
            (run.planID, run.written) = (stopped.planID, stopped.written)
        }
        keep(run, projectID: projectID)
    }

    func changeRun(projectID: UUID, _ change: (inout AutopilotRun) -> Void) {
        guard var run = run(projectID: projectID) else { return }
        change(&run)
        keep(run, projectID: projectID)
    }

    func forgetRun(projectID: UUID) { store.removeObject(forKey: Self.runKey(projectID)) }

    private func keep(_ run: AutopilotRun, projectID: UUID) {
        store.set(try? JSONEncoder().encode(run), forKey: Self.runKey(projectID))
    }

    /// Nil when nothing was stopped, or before there was a plan: then the request is planned.
    func rest(of record: ProjectRecord) -> AutopilotRest? {
        guard let run = run(projectID: record.id) else { return nil }
        if let written = run.written { return .check(written) }
        guard let plan = record.project.artifactCreationPlan, plan.id == run.planID else { return nil }
        return plan.isFullyApplied ? .check(plan.completedPaths) : .files(plan)
    }
}

extension WorkspaceStore {
    /// The runs the app ended in the middle of, said once at the next start, in the project and in the chat that asked.
    func tellStoppedRuns() {
        let requests = AutopilotRequests.shared
        var told = false
        for record in library.records {
            guard let run = requests.run(projectID: record.id), !run.isTold else { continue }
            let asked = requests.asked(projectID: record.id)
            let message = ChatAutopilotWords.stopped(asked.isEmpty ? run.text : asked, pictures: run.pictures, rest: requests.rest(of: record))
            say(message, in: record.id)
            if let chatID = run.chatID { say(ChatAutopilotWords.forChat(message), in: chatID) }
            if run.pictures > 0 { requests.forgetRun(projectID: record.id) } else { requests.changeRun(projectID: record.id) { $0.isTold = true } }
            told = true
        }
        if told { persist() }
    }

    /// 「続けて」 right under a report that says to write it: the run is meant, whichever mode is chosen. It opens the sheet
    /// 「書き込み先を選ぶ」, which writes nothing by itself.
    var carriesOnFromReport: Bool {
        guard chatAutopilotAvailable, let chat = library.selectedRecord, chat.autopilotProjectID != nil, CodeChatIntent.isContinue(instruction),
              let last = chat.project.conversation.last, last.role == .assistant else { return false }
        return last.content.contains("「続けて」と書")
    }

    /// The plan a run of this project starts with is what 「続けて」 goes on with, should it be stopped.
    func keepPlan(_ plan: ArtifactCreationPlan, ofRunIn projectID: UUID) {
        guard autopilotFileEditContext?.projectID == projectID else { return }
        AutopilotRequests.shared.changeRun(projectID: projectID) { run in
            run.planID = plan.id
            run.written = plan.isFullyApplied ? plan.completedPaths : nil
        }
    }
}

extension FileChangeAutopilot {
    /// The rest of a plan that was stopped. The project is not checked first: with files of the plan missing it need not build.
    func resume(_ session: FileChangeSession, request: String) {
        guard let plan = session.artifactPlan else { return }
        Self.keepTestsRequested(request, root: session.rootPath)
        onReport?(ChatAutopilotWords.carriesOn(plan))
        start(session, saved: plan.completedPaths)
    }
}

extension ChatAutopilotWords {
    static func stopped(_ asked: String, pictures: Int, rest: AutopilotRest?) -> String {
        let line = asked.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let opening = "前回、「\(line.count > 40 ? line.prefix(39) + "…" : line)」の途中で Factory が終わりました。"
        if pictures > 0 {
            return opening + "付けてもらった画像 \(pictures) 枚は読み終わる前だったので、残っていません。画像を付けて、もう一度頼んでください。"
        }
        let state = switch rest {
        case .files(let plan) where plan.completedCount == 0: "計画は立てましたが、ファイルはまだ書いていません。"
        case .files(let plan): "計画した \(plan.targets.count) つのファイルのうち \(plan.completedCount) つまで書いて、保存してあります。"
        case .check: "計画したファイルは全部書いて、保存してあります。ビルドとテストに通るかを確かめ終わる前でした。"
        case nil: "頼まれたことには、まだ手を付けていません。"
        }
        return opening + state + "「続けて」と書けば、続きから進めます。"
    }

    static func carriesOn(_ plan: ArtifactCreationPlan) -> String {
        let left = plan.targets.filter { !plan.completedPaths.contains($0.relativePath) }.map { ($0.relativePath as NSString).lastPathComponent }
        return "前回の続きから進めます。" + (plan.completedCount == 0 ? "" : "計画した \(plan.targets.count) つのファイルのうち \(plan.completedCount) つは書いてあります。")
            + "残りの \(left.count) つを作ります: " + left.joined(separator: "、")
    }
}
