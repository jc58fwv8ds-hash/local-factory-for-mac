import Foundation
import HarnessCore

/// The model's server went away while it worked. 2026-12-24: it ended while the second file of a plan was being written, and the
/// run was over three seconds later with 「案を作れませんでした(Backburnerへ接続できませんでした。サーバーを起動してください。応答を解析できません)。」:
/// the name of another program, no way on, and the plan forgotten. Asking again is all it takes: every request starts the
/// server first when it does not answer.
enum ModelStop {
    /// How often in a row it is started again for the same piece of work.
    static let maximumRestarts = 2

    static func isOne(_ error: Error) -> Bool {
        if case InferenceError.connectionFailed = error { return true }
        if case InferenceError.emptyResponse = error { return true }
        return error is Rem5Server.Failure || error is BackburnerServer.Failure
    }

    /// What is not installed, or finds its place taken, is not there a moment later either.
    static func mayComeBack(_ error: Error) -> Bool {
        switch error {
        // A stop before any body arrives (emptyResponse) is the same kind of gone-and-might-return as a dropped
        // connection (Eden B, 2026-12-26: this path's own 2-attempt loop is for an unfinished-code retry, not this).
        case InferenceError.connectionFailed, InferenceError.emptyResponse,
             Rem5Server.Failure.didNotStart, BackburnerServer.Failure.didNotStart: true
        default: false
        }
    }

    /// The end of a run that has no model left; 「続けて」 goes on with what is left of its plan.
    static func ended(_ error: Error, model: String, saved: [String], passed: Bool) -> String {
        let reason = if case InferenceError.connectionFailed = error { "モデル(\(model))が、起動し直しても途中で止まります。" }
            else { "モデル(\(model))が動かなくなりました。\(error.localizedDescription)" }
        let names = NSOrderedSet(array: saved.map { ($0 as NSString).lastPathComponent }).array.compactMap { $0 as? String }
        let kept = names.isEmpty ? "ファイルは、まだ変えていません。"
            : "\(names.joined(separator: "、")) は保存してあります(" + (passed ? "ビルドとテストには通っています" : "ビルドとテストでは、まだ確かめていません") + ")。"
        return reason + (reason.hasSuffix("。") ? "" : "。") + kept + "「続けて」と書けば、モデルを起動し直して、続きから進めます。"
    }
}

extension FileChangeAutopilot {
    /// Asks for the same file once more when the model stopped while it wrote; the run ends when it does not come back. False
    /// when the answer failed for another reason.
    func asksAfterModelStop(_ session: FileChangeSession) -> Bool {
        guard let stop = modelStop else { return false }
        modelStop = nil
        guard startsModelAgain(stop) else { endsWithoutModel(stop, session.secondWriter ?? session.model); return true }
        let path = session.isCreatingNewFile ? session.newFileRelativePath : session.document?.relativePath ?? ""
        onReport?("モデルが途中で止まりました。起動し直して、\((path as NSString).lastPathComponent) を書き直します。")
        session.askAI()
        return true
    }

    /// The same for the plan of a request.
    func planLost(_ stop: Error, model: ModelSelection?, retry: () -> Void) {
        guard startsModelAgain(stop) else { return endsWithoutModel(stop, model) }
        onReport?("モデルが途中で止まりました。起動し直して、計画を立て直します。")
        retry()
    }

    func startsModelAgain(_ stop: Error) -> Bool {
        guard ModelStop.mayComeBack(stop), modelStops < ModelStop.maximumRestarts else { return false }
        modelStops += 1; toldModelStop = true
        status = "モデルを起動し直しています…"
        return true
    }

    /// What a server that came back left to say (ModelRecoveryNotice), unless this run has told that stop itself: the same stop
    /// was said twice (2026-12-25). "scripted" is the test suite's own stand-in model (ScriptedRun): skipped so this one
    /// global is not a point where any of the hundreds of unrelated scripted runs can race for a notice meant for another.
    func tellsRecovery(of model: ModelSelection) async {
        guard model.identifier != "scripted" else { return }
        let notice = await ModelRecoveryNotice.shared.take()
        if let notice, !toldModelStop { onReport?(notice) }
        toldModelStop = false
    }

    /// Closed, not over: the plan is kept, and requests that wait do not start without a model.
    func endsWithoutModel(_ stop: Error, _ model: ModelSelection?) {
        finish(ModelStop.ended(stop, model: model?.displayName ?? "", saved: savedFiles, passed: passedBeforeRepair != nil), closed: true)
    }
}

extension FileChangeSession {
    /// The words are for the screen; that the model itself stopped is for the run, which can ask again.
    func generationFailed(_ error: Error) {
        autopilot.modelStop = ModelStop.isOne(error) ? error : nil
        errorMessage = error.localizedDescription
        onGenerationEvent(.failed(error.localizedDescription))
    }
}
