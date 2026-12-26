import HarnessCore
import Testing

struct StepCheckTests {
    // 2026-11-16: the step asked to stop translating every partial result; the change only skipped the same sentence twice.
    @Test func aChangeThatLeavesOutTheStepIsSentBackWithWhatIsMissing() {
        let diff = StepCheck.diffText([
            FileDiffLine(kind: .context, oldLineNumber: 1, newLineNumber: 1, text: "func handle(_ t: String) {"),
            FileDiffLine(kind: .addition, oldLineNumber: nil, newLineNumber: 2, text: "    if t == last { return }")
        ])
        #expect(diff == "+     if t == last { return }")
        let ask = StepCheck.request(step: "途中結果のたびに訳すのをやめ、区切りごとに 1 回だけ訳す", path: "App/Controller.swift", diff: diff)
        #expect(ask.contains("途中結果のたびに訳すのをやめ") && ask.contains("MISSING:"))
        #expect(StepCheck.missing(from: "OK") == nil)
        #expect(StepCheck.missing(from: "MISSING: 途中結果をまだ毎回訳しています。") == "途中結果をまだ毎回訳しています。")
        #expect(StepCheck.feedback("x").contains("全文を書き直して"))
        #expect(StepCheck.missingNoted(in: "直して" + StepCheck.feedback("途中結果を毎回訳している")) == "途中結果を毎回訳している")
        #expect(StepCheck.missingNoted(in: "直して") == nil)
    }

    @Test func theCheckSeesWhatTheFileAlreadyHad() {
        let ask = StepCheck.request(step: "使えないときは代わりの聞き取りを使う", path: "App/Listener.swift", diff: "+ let a = 1",
                                    file: "func startFallback() { recognizer.recognitionTask(with: request) }")
        #expect(ask.contains("変更後のファイル全文"))
        #expect(ask.contains("recognitionTask(with: request)"))
        #expect(ask.contains("前からあって今回変えていない部分でも"))
    }

    @Test func aLongFileShowsTheFunctionsTheStepNames() {
        let filler = (0..<400).map { "    func filler\($0)() { let value = \($0) * 2; print(value, \"padding text for length\") }" }.joined(separator: "\n")
        let file = "final class Controller {\n" + filler + "\n    func handleTranscript(_ text: String) {\n        queue.append(text)\n    }\n}"
        #expect(file.count > StepCheck.maximumFileCharacters)
        let ask = StepCheck.request(step: "handleTranscript に途中の文を送らない", path: "C.swift", diff: "+ x", file: file)
        #expect(ask.contains("queue.append(text)"))
        #expect(ask.contains("handleTranscript"))
        #expect(!ask.contains("filler399"))
    }

    /// 2026-12-23: asked as an empty change, the check said OK to a placeholder screen that the step wanted replaced.
    @Test func anUnchangedFileIsAskedAboutAsItIsNow() {
        let ask = StepCheck.unchangedRequest(step: "body で PlantListView() を返す", path: "App/ContentView.swift", file: "Text(\"変更後のファイル\")")
        #expect(ask.contains("いまのファイル全文:\nText(\"変更後のファイル\")") && ask.contains("body で PlantListView() を返す"))
        #expect(ask.contains("最後の 1 行に") && ask.contains("このファイルですべきことが無い") && !ask.contains("足した行"))
        let long = "func one() { a() }\n" + String(repeating: "// text\n", count: 3_000)
        let excerpt = StepCheck.unchangedRequest(step: "one を直す", path: "C.swift", file: long)
        #expect(excerpt.contains("いまのファイルは長いので") && excerpt.contains("a()") && !excerpt.contains("変更後"))
    }

    /// What was found comes first: an OK beside one of the points is not the verdict.
    @Test func theVerdictAboutAnUnchangedFileIsItsLastLine() {
        #expect(StepCheck.verdict(from: "1. 題名 → 19 行目でそうなっている\n2. 閉じるボタン → 無くてよい\n\n**OK**", atEnd: true) == .ok)
        #expect(StepCheck.verdict(from: "OK\n1. 題名 → まだ「植物を追加」", atEnd: true) == .unreadable)
        #expect(StepCheck.verdict(from: "1. 題名 → OK\n2. 並べ方 → まだ\n\n**MISSING:** 並べ方がまだ古いままです。", atEnd: true)
            == .missing("並べ方がまだ古いままです。"))
        #expect(StepCheck.verdict(from: "1. 題名 → 19 行目\nOK") == .unreadable)   // a change is still judged by its first line
    }

    @Test func indentationOnlyChangesAreLeftOut() {
        let diff = StepCheck.diffText([
            FileDiffLine(kind: .removal, oldLineNumber: 1, newLineNumber: nil, text: "        let a = 1"),
            FileDiffLine(kind: .addition, oldLineNumber: nil, newLineNumber: 1, text: "                let a = 1"),
            FileDiffLine(kind: .addition, oldLineNumber: nil, newLineNumber: 2, text: "        outStatus.pointee = .noDataNow")
        ])
        #expect(diff == "+         outStatus.pointee = .noDataNow")
    }

    @Test func notYetNotedReadsBackWhatUnchangedFeedbackAdded() {
        let instruction = "直して" + StepCheck.unchangedFeedback("body がまだ空のままです。")
        #expect(StepCheck.notYetNoted(in: instruction) == "body がまだ空のままです。")
        #expect(StepCheck.notYetNoted(in: "直して") == nil)
    }

    @Test func aLongFileWithNoNamedFunctionShowsItsStartInstead() {
        let filler = (0..<400).map { "    func filler\($0)() { let value = \($0) * 2; print(value, \"padding text for length\") }" }.joined(separator: "\n")
        let file = "final class Controller {\n" + filler + "\n}"
        #expect(file.count > StepCheck.maximumFileCharacters)
        let ask = StepCheck.request(step: "handleTranscript に途中の文を送らない", path: "C.swift", diff: "+ x", file: file)
        #expect(ask.contains("長いので先頭だけ"))
        #expect(ask.contains("filler0"))
    }

    /// 2026-12-26, redo-26 (eden-clone-wt-96, real-use evidence): a row's delete button was already correctly on
    /// .trailing (the side that appears on a left swipe); the check judged 「左にスワイプしたら削除できるようにする」 as
    /// still not done, and the rewrite that followed turned the untouched .leading edit button into a second delete
    /// button, losing edit entirely. Confirmed against the actual evidence files
    /// (~/local-factory-evidence-20261224/accept/relay-fault/requests/095558-2134378.json and
    /// diag/watch-redo-26.log.snaps/095612.656_…PlantRowView.swift) before this fix: the request asked to rewrite
    /// .leading into a delete button, and the resulting file has onDelete(plant) on both .trailing and .leading.
    @Test func swipeChecksAreToldTheEdgeIsOppositeTheSwipeDirection() {
        let diff = "+         .swipeActions(edge: .leading) {"
        let askedAboutAChange = StepCheck.request(step: "植物の行を左にスワイプしたら削除できるようにする", path: "PlantRowView.swift", diff: diff)
        #expect(askedAboutAChange.contains("edge: .trailing は指を左にスワイプしたときに出て"))

        let askedAboutAnUnchangedFile = StepCheck.unchangedRequest(
            step: "植物の行を左にスワイプしたら削除できるようにする", path: "PlantRowView.swift",
            file: ".swipeActions(edge: .trailing) { Button(role: .destructive) { onDelete(plant) } }")
        #expect(askedAboutAnUnchangedFile.contains("edge: .leading は指を右にスワイプしたときに出ます"))

        // A step with no swipeActions in sight stays as it was — the note would be noise, not help.
        let unrelated = StepCheck.request(step: "ボタンの色を変える", path: "RowView.swift", diff: "+ .tint(.red)")
        #expect(!unrelated.contains("スワイプする向き"))
    }

    // 2026-11-25 review: an answer that could not be read was taken as OK and the change was saved as checked.
    @Test func anUnreadableAnswerIsNotAPass() {
        #expect(StepCheck.verdict(from: "OK") == .ok)
        #expect(StepCheck.verdict(from: "OK。\n変更は頼まれたとおりです。") == .ok)
        #expect(StepCheck.verdict(from: "**OK**") == .ok)
        #expect(StepCheck.verdict(from: "MISSING: 途中結果をまだ毎回訳しています。") == .missing("途中結果をまだ毎回訳しています。"))
        #expect(StepCheck.verdict(from: "") == .unreadable)
        #expect(StepCheck.verdict(from: "確認しましたが、判断できません。") == .unreadable)
        #expect(StepCheck.verdict(from: "OKAY, but the listener is still missing") == .unreadable)
        #expect(StepCheck.verdict(from: "MISSING:") == .unreadable)
        #expect(StepCheck.missing(from: "判断できません") == nil)
    }
}
