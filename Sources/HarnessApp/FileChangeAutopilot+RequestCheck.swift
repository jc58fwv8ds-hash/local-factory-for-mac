import Foundation
import HarnessCore

/// What was asked for and cannot be done in the finished app yet, while it is being put right.
struct RequestFixes {
    var rounds = 0
    /// What cannot be done yet, for the chat; set while a plan for it is written and checked.
    var missing: String?
    /// The run as it was before that plan: the check that passed, how many files were saved, and the checked steps.
    var report: ProjectValidationReport?
    var savedBefore = 0
    var stepChecked: [String: Int] = [:]
    /// The first change of each file since then.
    var changes: [FileChangeProposal] = []
    /// What stays undone at the end, and whether the last answer could not be read.
    var left: String?
    var unread = false

    mutating func keep(_ change: FileChangeProposal) {
        guard missing != nil, !changes.contains(where: { $0.relativePath == change.relativePath }) else { return }
        changes.append(change)
    }
}

/// The finished app, read against the words of the request.
extension FileChangeAutopilot {
    /// The build and tests passed: is there something the person asked for and cannot do yet? Then a plan for just that is
    /// written. True when the run goes on (or has ended here); false when its end can be told.
    func repairsWhatIsMissing(_ session: FileChangeSession, report: ProjectValidationReport) async -> Bool {
        requestFixes.missing = nil; requestFixes.left = nil; requestFixes.unread = false
        guard !Self.testsRequested(root: rootPath), let model = session.model,
              let request = session.artifactPlan?.instruction ?? Self.currentRequest(root: rootPath),
              case let words = RequestCheck.words(request),
              let question = RequestCheck.question(
                request: request, looksForTrouble: !VagueRequestAnswer.isOne(request)
                    && (CodeChatIntent.mentionsCrash(words) || CodeChatIntent.mentionsNotWorking(words)),
                rootURL: URL(fileURLWithPath: rootPath)) else { return false }
        status = "頼まれたことが画面からできるかを、コードを読んで確かめています…"
        passedBeforeRepair = report
        let verdict = RequestCheck.verdict(from: await answer(session, model: model, to: question, tokens: 3_000,
                                                              structured: .requestCheck, context: 32_768))
        guard isOn else { return true }
        if let modelStop { endsWithoutModel(modelStop, model); return true }
        passedBeforeRepair = nil
        guard case let .missing(asked, fixes) = verdict else {
            requestFixes.unread = verdict == .unreadable
            return false
        }
        let missing = asked.prefix(3).map { "「\($0.prefix(60))」" }.joined() + (asked.count > 3 ? "など" : "")
        requestFixes.left = missing
        // Files this run made are no news to the plan.
        if let files = try? await session.editor.editableFiles(rootPath: rootPath) { session.files = files }
        guard requestFixes.rounds < RequestCheck.maximumRounds, repairRounds < Self.maximumRepairRounds,
              let plan = RequestCheck.plan(fixes, request: request, existingPaths: session.files.map(\.relativePath)) else { return false }
        await session.startArtifactPlan(plan)
        guard session.artifactPlan?.id == plan.id else { return false }
        requestFixes = RequestFixes(rounds: requestFixes.rounds + 1, missing: missing, report: report, savedBefore: savedFiles.count,
                                    stepChecked: stepChecked)
        for target in plan.targets { stepChecked[target.relativePath] = nil }
        repairRounds += 1; retriedUnchanged = false
        onPlan?(plan)
        let names = plan.targets.map { ($0.relativePath as NSString).lastPathComponent }.joined(separator: "、")
        status = "まだできない所を直しています(\(names))…"
        onReport?("ビルドとテストは通りましたが、頼まれたことのうち\(missing)が、まだできない形でした。\(names) を直します。")
        session.askAI()
        return true
    }

    /// Fixes that do not come through are taken back: the app as it passed before them is worth more than one that does not
    /// build. The run then ends with that check, and says what cannot be done yet. False when no such fixes are on their way.
    func takesFixesBack() -> Bool {
        guard let missing = requestFixes.missing, let report = requestFixes.report else { return false }
        let names = requestFixes.changes.map { ($0.relativePath as NSString).lastPathComponent }
        for change in requestFixes.changes {
            let file = URL(fileURLWithPath: rootPath).appendingPathComponent(change.relativePath)
            if change.operation == .creation {
                try? FileManager.default.removeItem(at: file)
            } else {
                try? change.originalContent.write(to: file, atomically: true, encoding: .utf8)
            }
        }
        savedFiles.removeLast(savedFiles.count - requestFixes.savedBefore)
        stepChecked = requestFixes.stepChecked
        requestFixes = RequestFixes(rounds: requestFixes.rounds, left: missing)
        if !names.isEmpty {
            onReport?("その直しはうまくいかなかったので、\(names.joined(separator: "、")) を直しの前に戻しました。")
        }
        finish(verdict(fixedLeftover: false, report: report))
        return true
    }
}
