import Foundation
import HarnessCore

/// A file of the plan that the writer gave back as it was.
extension FileChangeAutopilot {
    /// Whether the step is already in the file is asked before the writer is asked again (2026-12-23: the plan named a second
    /// file only in case, 「上書きしていなければ変更不要」; the writer rightly answered 「変更なし」, was told that its answer could not be
    /// used, and then showed the screen a second way, only to have changed something). False when this is not such a file:
    /// the caller goes on as for any answer that cannot be used.
    func judgesUnchanged(_ session: FileChangeSession) -> Bool {
        guard session.errorMessage?.contains("変更内容がありません") == true, session.repairProgress == nil,
              !session.aiInstruction.hasPrefix(BuildRepairTarget.instructionOpening),
              let step = session.artifactPlan?.currentTarget?.instruction, let file = session.document,
              let model = session.secondWriter ?? session.model,
              StepCheck.missingNoted(in: session.aiInstruction) == nil else { return false }
        let name = (file.relativePath as NSString).lastPathComponent
        if carriesSmallRewrites {
            onReport?("\(name) はすでに頼まれた形になっていたので、そのままにしました。")
            Task { await alreadyDone(session) }
            return true
        }
        if let missing = StepCheck.notYetNoted(in: session.aiInstruction) {
            // Told what is not there yet, and still unchanged: not 「すでに頼まれた形」. The others go on and the end names it.
            stepChecked[file.relativePath] = StepCheck.maximumChecks + 1
            onReport?("\(name) は、もう一度頼んでも変わらなかったので、変えずに先へ進みます(\(missing.prefix(80)))。")
            Task { await alreadyDone(session) }
            return true
        }
        guard !retriedUnchanged else { return false }
        status = "すでに頼まれた形になっているかを確かめています…"
        Task {
            let verdict = StepCheck.verdict(from: await answer(session, model: model, to: StepCheck.unchangedRequest(
                step: step, path: file.relativePath, file: file.content), tokens: 700), atEnd: true)
            guard isOn else { return }
            switch verdict {
            case .ok:
                onReport?("\(name) はすでに頼まれた形になっていたので、そのままにしました。")
                await alreadyDone(session)
            case let .missing(missing):
                asksAgain(session, adding: StepCheck.unchangedFeedback(missing))
            case .unreadable:
                asksAgain(session, adding: Self.unusableNote)
            }
        }
        return true
    }

    static let unusableNote = "\n前回の案は使えませんでした(変更がない、または形式が崩れていた)。ファイル全体を、空白を続けずに最後まで書いてください。"

    /// The writer once more after an answer that could not be used.
    func asksAgain(_ session: FileChangeSession, adding note: String) {
        retriedUnchanged = true
        repairRounds += 1
        if !session.aiInstruction.contains("前回の案は") { session.aiInstruction += note }
        status = "もう一度直しています(\(repairRounds)/\(Self.maximumRepairRounds) 回目)…"
        session.askAI()
    }

    /// What the model says about a file and its step; empty when no answer came, which is no verdict.
    func answer(_ session: FileChangeSession, model: ModelSelection, to question: String, tokens: Int = 400,
                structured: InferenceStructuredOutput? = nil, context: Int? = nil) async -> String {
        let request = InferenceRequest(runtime: model.runtime, modelIdentifier: model.identifier,
                                       messages: [InferenceMessage(role: .user, content: question)],
                                       maximumOutputTokens: tokens, structuredOutput: structured,
                                       minimumContextTokens: context, temperature: 0)
        while isOn {
            var answer = ""
            do {
                for try await piece in await session.inferenceProvider.events(for: request) { answer += piece }
                modelStops = 0
                await tellsRecovery(of: model)
                return answer
            } catch {
                guard ModelStop.isOne(error) else { return "" }
                guard startsModelAgain(error) else { modelStop = error; return "" }
                onReport?("モデルが途中で止まりました。起動し直して、もう一度確かめます。")
            }
        }
        return ""
    }

    /// The file stays as it is: on to the next one, or the end.
    func alreadyDone(_ session: FileChangeSession) async {
        guard await session.skipToNextArtifactTarget() else {
            if savedFiles.count == requestFixes.savedBefore, takesFixesBack() { return }
            // Files this run saved are checked before anything is said to pass (2026-11-11: 「通っています」 was said with a
            // compile error left in the file saved just before).
            if !savedFiles.isEmpty {
                status = "保存したファイルをビルドとテストで確かめています…"
                session.validation.start(onComplete: { _ in })
                return
            }
            let leftOut = stepChecked.filter { $0.value > StepCheck.maximumChecks }.keys.map { ($0 as NSString).lastPathComponent }
            guard leftOut.isEmpty else {
                return finish("\(leftOut.sorted().joined(separator: "、")) に、頼まれたことの一部を入れられませんでした。変えたファイルはありません。"
                    + "「続けて」と書けば、作り方を変えてもう一度試します。")
            }
            if let report = lastPassing {
                if await repairsWhatIsMissing(session, report: report) { return }
                if requestFixes.left != nil { return finish(verdict(fixedLeftover: false, report: report)) }
            }
            // The repair before the request may have done it as well (2026-12-23: it had changed the title that was asked for,
            // and 「すでにできていました」 hid that this run had changed a file).
            let repaired = Set(repairedFirst).map { ($0 as NSString).lastPathComponent }.sorted().joined(separator: "、")
            return finish(repaired.isEmpty ? "頼まれたことは、すでにできていました(ビルドとテストは通っています)。"
                : "頼まれたことは、もう入っています。先に直した \(repaired) のほかに、変えたファイルはありません(ビルドとテストは通っています)。", good: true)
        }
        retriedUnchanged = false
        status = "次のファイル(\(session.selectedPath ?? session.newFileRelativePath))を作っています…"
        session.askAI()
    }
}
