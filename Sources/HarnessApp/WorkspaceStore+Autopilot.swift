import Foundation
import HarnessCore

/// The code chat as the way in (2026-11-10, the user: 「このチャット欄での僕の操作程度でファクトリーの操作も済む様になる
/// ことを実現してね」): a request sent in the code chat of a project with a source is built 「おまかせ」 — files planned,
/// written, built, tested and fixed — and how it goes is written back into the chat. A question is answered as before.
extension WorkspaceStore {
    func submitCodeAutopilot() -> Bool {
        // A Swift package keeps its own chat change (ChatChange); 「おまかせ」 is for the projects it does not take, such as
        // an iPhone app, whose code-chat requests used to end as text.
        guard workspaceMode == .code, chatCodeChangeContext == nil, documentAttachments.isEmpty, attachedFolder == nil,
              let record = library.selectedRecord, record.sourceLocation != nil else { return false }
        var text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        // 「1はA」: an answer to what a vague request was answered with.
        let answer = VagueRequestAnswer(text, conversation: record.project.conversation)
        if keepsAsItIs(answer, typed: text, in: record.id) { return true }
        // 「続けて」: the last request again, from where the project now is (2026-11-10).
        let continues = answer == nil && CodeChatIntent.isContinue(text)
        let continuation = continues ? autopilotContinuation(of: record) : nil
        // 「続けて」 after a split message: the requests of it not yet done well, one after another (2026-11-12).
        if case .unfinished(let left) = continuation {
            chatAutopilot.asking[record.id] = nil
            library.updateSelectedProject { $0.conversation.append(ConversationMessage(role: .user, content: text, origin: .user)) }
            appendAssistantNote(ChatAutopilotWords.carriesOn(left.count))
            instruction = ""
            AutopilotRequests.shared.request(all: left, projectID: record.id)
            return true
        }
        // 「その案で作って」: the request and the answer it points at go with it (2026-11-16: it was planned from those five
        // words alone, and the plan rebuilt the whole translation flow instead of the glossary that had been asked for).
        let followUp = continues ? nil : answer?.request ?? CodeChatFollowUp.request(text, conversation: record.project.conversation)
        if let followUp { text = followUp }
        if continues {
            guard case .last(let last) = continuation else { return false }
            text = last
        }
        guard !text.isEmpty, continues || answer != nil || !CodeChatIntent.isQuestion(instruction), let root = record.sourceLocation else { return false }
        if !continues { startsAnew(record) }
        AutopilotRequests.shared.asks(answer?.request ?? CodeChatFollowUp.asked(instruction, conversation: record.project.conversation), projectID: record.id)
        let pictures = takeAutopilotPictures()
        let typed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        chatAutopilot.asking[record.id] = nil   // asked here, not in a chat
        library.updateSelectedProject { $0.conversation.append(ConversationMessage(role: .user, content: typed, origin: .user)) }
        appendAssistantNote(ChatAutopilotWords.starting(answer))
        instruction = ""
        runAutopilot(text, in: record.id, root: root, pictures: pictures, splits: !continues && followUp == nil)
        return true
    }

    /// A new request (not 「続けて」) is planned on its own; what was left of the last one is no longer the job.
    private func startsAnew(_ record: ProjectRecord) {
        if let root = record.sourceLocation { FileChangeAutopilot.setPendingRepair(false, root: root) }
        AutopilotRequests.shared.forgetUnfinished(projectID: record.id)
    }

    /// AUTOPILOT chosen in a project (2026-12-24: 「続けて」 was sent as a request of its own there).
    func requestAutopilot(in record: ProjectRecord) {
        let requests = AutopilotRequests.shared, typed = instruction
        let answer = VagueRequestAnswer(typed, conversation: record.project.conversation)
        if keepsAsItIs(answer, typed: typed, in: record.id) { return }
        chatAutopilot.asking[record.id] = nil   // asked here, not in a chat
        instruction = ""
        switch answer == nil && CodeChatIntent.isContinue(typed) ? autopilotContinuation(of: record) : nil {
        case .unfinished(let left): requests.request(all: left, projectID: record.id)
        case .last(let last): requestAutopilot(last, in: record)
        case nil:
            startsAnew(record)
            if let kept = answer?.keptNote { note(kept, to: record.id) }
            requests.asks(answer?.request ?? typed, projectID: record.id)
            requestAutopilot(answer?.request ?? typed, in: record)
        }
    }

    /// Planned as it is written, but for a vague one, which is read first.
    private func requestAutopilot(_ text: String, in record: ProjectRecord) {
        guard CodeChatIntent.wantsOnlyBetter(VagueRequest.words(text)), let root = record.sourceLocation else {
            return AutopilotRequests.shared.request(text, projectID: record.id)
        }
        runAutopilot(text, in: record.id, root: root, pictures: AutopilotPictures(), splits: false)
    }

    /// What 「続けて」 carries on with in a project: what is left of a split message, or its last request.
    func autopilotContinuation(of record: ProjectRecord) -> AutopilotContinuation? {
        let stopped = AutopilotRequests.shared.run(projectID: record.id)?.text
        var left = AutopilotRequests.shared.unfinished(projectID: record.id)
        // The one that was stopped in the middle first: its plan is there.
        if let index = left.firstIndex(where: { $0 == stopped }) { left.insert(left.remove(at: index), at: 0) }
        if !left.isEmpty { return .unfinished(left) }
        // After a restart the last request is the latest one in this project's chat that asked for work.
        // Not an earlier 「続けて」 itself (2026-11-18: taken as the request, it was planned as the goal 「続けて」 and the run
        // went back to old, unrelated work).
        let fromChat = record.project.conversation.last {
            $0.role == .user && !CodeChatIntent.isContinue($0.content) && CodeChatIntent.asksForWork($0.content)
        }?.content
        return (stopped ?? AutopilotRequests.shared.lastText[record.id] ?? fromChat).map { .last($0) }
    }

    /// An attached screenshot goes with the request as its text, where it is on the screen, and what a model that sees
    /// pictures makes of it and of any markup drawn on it (2026-11-11). Taken off the composer.
    func takeAutopilotPictures() -> AutopilotPictures {
        let transcripts = visualAttachments.items.compactMap { item in
            item.textInspection.transcript.flatMap { ScreenshotDescription.describe(name: item.descriptor.displayName, lines: $0.lines) }
        }
        let images = visualAttachments.inferenceImages
        visualAttachments.clear()
        return AutopilotPictures(transcripts: transcripts, images: images)
    }

    /// The way of every request from here on, typed in the project or in a chat (WorkspaceStore+ChatAutopilot).
    func runAutopilot(_ text: String, in id: UUID, root: String, pictures: AutopilotPictures, splits: Bool, looksForTrouble: Bool = true) {
        let images = pictures.images
        // One that waits for a run of the same project to end is kept when its own begins.
        if autopilotFileEditContext?.projectID != id {
            AutopilotRequests.shared.startsRun(text, chatID: chatAutopilot.asking[id]?.chatID, pictures: images.count, projectID: id)
        }
        // Stopped in the middle: on with the rest of it, with nothing looked for or read once more.
        if images.isEmpty, let record = library.records.first(where: { $0.id == id }), AutopilotRequests.shared.rest(of: record) != nil {
            chatAutopilot.preparing.remove(id)
            return AutopilotRequests.shared.request(text, projectID: id)
        }
        // Not for a new app: there is nothing to make better yet.
        if images.isEmpty, looksForTrouble, runsVagueRequest(text, in: id, root: root) { return }
        // 「落ちる」: the iPhone's crash reports go with the request; 「動かない」: what in the code would keep it from working.
        // An answer holds the words of the question it was given to, which report nothing.
        let looksForTrouble = looksForTrouble && !VagueRequestAnswer.isOne(text)
        let crash = looksForTrouble && CodeChatIntent.mentionsCrash(text)
        let trouble = crash || looksForTrouble && CodeChatIntent.mentionsNotWorking(text)
        let several = splits && RequestSplitting.mayHoldSeveral(text)
        guard trouble || !images.isEmpty || several else {
            chatAutopilot.preparing.remove(id)
            return AutopilotRequests.shared.request(text, projectID: id)
        }
        chatAutopilot.preparing.insert(id)
        if !images.isEmpty { note("付けてもらった画面写真を\(images.count > 1 ? " \(images.count) 枚とも" : "")見ています。書き込みがあれば、それも読みます。", to: id) }
        if trouble { note(crash ? "アプリが止まった原因を、iPhone から調べています。" : "うまく動かない原因を調べています。", to: id) }
        Task { [weak self] in
            // A picture given for its look goes as measured values, without what is written or shown on it.
            let taste = await self?.tasteRequest(text, images: images, root: root, projectID: id)
            let seen = images.isEmpty || taste != nil ? nil : await self?.describeScreenshots(images, request: text)
            let picturesText = taste ?? ([seen.map { "画面写真から読み取ったこと:\n" + $0 }].compactMap { $0 } + pictures.transcripts).joined(separator: "\n\n")
            let context = crash ? await self?.crashContext(root: root) ?? nil : nil
            // What the app wrote while it ran on the iPhone (2026-11-13), and what it shows.
            let console = trouble ? DeviceConsoleLog.tail(projectRoot: root) : []
            // Patterns over a whole try (a sentence handled again and again, the same failure each time) are looked for in
            // more of the log than the model is shown (2026-11-16: 40 lines held one step of a long run of growing pieces).
            let wide = trouble ? DeviceConsoleLog.lastRun(projectRoot: root) : []
            // What the iPhone's own record shows goes with every request of the message (2026-11-16: split into 「訳が散発的に
            // される」 and 「訳されなくなった」, neither had a word the code knew as trouble, and the finding reached neither plan).
            let shown = trouble ? NotWorkingHints.fromConsole(wide) + NotWorkingHints.repeatedFailures(wide, rootURL: URL(fileURLWithPath: root))
                + NotWorkingHints.growingPieces(wide) + NotWorkingHints.batchedPieces(wide) : []
            let hints = (trouble ? NotWorkingHints.hints(rootURL: URL(fileURLWithPath: root), request: text) : []) + shown
            if let self, trouble { self.noteTrouble(crash: crash, summary: context?.summary, hints: hints, projectID: id) }
            if let self, console.count > 1 { self.note("iPhone で動いていたときの記録も読みました(最後の \(console.count) 行)。", to: id) }
            // The app was opened again by hand, so the record stops before what the person saw (2026-11-13).
            if let self, console.last == DeviceConsoleLog.closedNote {
                self.note("ただ、iPhone の記録はアプリを一度閉じた所で終わっていて、そのあと開き直してからの様子は残っていません。"
                    + "次に試すときは、Factory が開いたアプリを閉じずにそのまま使ってください。", to: id)
            }
            let found = ([context?.detail].compactMap { $0 } + hints
                + (console.count > 1 ? ["iPhone で動いていたときのアプリの出力(最後の部分。止まった直前に何が起きたかの手がかり):\n" + console.joined(separator: "\n")] : []))
                .joined(separator: "\n")
            // One request back from the splitter is the message itself, not the splitter's shorter retelling of it
            // (2026-11-16: 「その案で作って」 came back alone, without the request and the answer it had been given with).
            let split = several && !LookOnlyCheck.isAsked(taste ?? "") ? await self?.splitRequests(text, pictures: seen) ?? [text] : [text]
            let items = split.count > 1 ? split : [text]
            if items.count > 1, let self {
                self.note("依頼を \(items.count) 件に分けました。順に進めます。\n" + items.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"), to: id)
            }
            let requests = items.map { item -> String in
                let troubled = CodeChatIntent.mentionsCrash(item) || CodeChatIntent.mentionsNotWorking(item) || items.count == 1
                let findings = troubled ? found : shown.joined(separator: "\n")
                return ([item, items.count > 1 ? "(利用者のメッセージ全体: \(text))" : nil, picturesText.isEmpty ? nil : picturesText,
                         findings.isEmpty ? nil : (items.count > 1 ? CodeChatIntent.sharedFindingsHeading : "調べてわかったこと:\n") + findings].compactMap { $0 }).joined(separator: "\n\n")
            }
            self?.chatAutopilot.preparing.remove(id)
            AutopilotRequests.shared.request(all: requests, projectID: id)
        }
    }
}

enum AutopilotContinuation {
    case unfinished([String]), last(String)
}

/// The pictures of a request: the text read in each, and the pictures themselves for a model that sees.
struct AutopilotPictures {
    var transcripts: [String] = []
    var images: [InferenceImage] = []
}

/// Whether a code-chat message asks for something to be made or changed; anything else stays a conversation
/// (「今の返答を言い直して。まだファイルは変えないでね」 is talk, not work).
enum CodeChatIntent {
    static func isQuestion(_ text: String) -> Bool { !asksForWork(text) }

    /// 「続けて」「進めて」 alone: carry on with the last request.
    static func isContinue(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: CharacterSet(charactersIn: "。.!！ 　"))
        return ["続けて", "進めて", "続けよう", "進めよう", "続きを", "続行", "やって", "お願い"].contains(cleaned)
    }

    /// 「iPhone に入れて」「実機で動かして」: the app onto the connected iPhone, not a change to the code.
    static func asksForDevice(_ text: String) -> Bool {
        let lowered = text.lowercased()
        guard ["iphone", "実機", "アイフォン", "スマホ"].contains(where: lowered.contains) else { return false }
        let fix = ["直して", "修正", "対応して", "作って", "追加", "足して"]
        return !fix.contains(where: text.contains)
            && ["入れて", "インストール", "動かして", "試して", "試したい", "起動して", "開いて", "転送"].contains(where: text.contains)
    }

    static func mentionsCrash(_ text: String) -> Bool {
        ["落ちる", "落ちた", "落ちて", "クラッシュ", "強制終了", "勝手に閉じ", "すぐ閉じ", "固まる", "フリーズ"].contains(where: text.contains)
    }

    static func mentionsNotWorking(_ text: String) -> Bool {
        ["動かない", "動かなかった", "機能していない", "機能しない", "反応しない", "何も起きない", "出ない", "鳴らない", "聞こえない",
         "読み上げない", "表示されない", "効かない", "止まる", "止まって", "おかしい", "変な読み", "読み間違", "ミス", "エラー",
         "効果なし", "効果がない", "皆無", "変わらず", "何も出ない", "無反応", "起こらない", "起きない", "反応がない",
         "遅れて", "数十秒", "始まらない", "始まらず", "何も始まら", "リアルタイム", "待たされ", "間に合わない",
         "ダメ", "だめ", "駄目", "使えない", "意味がない", "使い物にならない",
         "抜けが", "抜けも", "抜けて", "抜ける", "欠けて", "飛ばされ", "途切れ", "途中で切れ", "切れる", "切れて", "切られ",
         "諦め", "破綻", "疑わしい", "不自然", "精度が", "散発", "ときどきしか", "たまにしか", "されなくなった", "しなくなった",
         "なくなった", "されない", "されません"].contains(where: text.contains)
            || failedAction(text) || slowReport(text) || onlyShows(text)
    }

    /// 「演説って出るだけ」「英語しか出ない」: only something wrong comes out (2026-11-18: said after trying the app, it matched no
    /// word above and would have been answered as talk).
    static func onlyShows(_ text: String) -> Bool {
        text.range(of: #"(出る|出てくる|表示される|聞こえる|言う|読まれる|訳される|流れる)だけ"#, options: .regularExpression) != nil
            || text.range(of: #"しか(出|表示され|聞こえ|訳され|読まれ)(ない|ません)"#, options: .regularExpression) != nil
    }

    /// 「…が遅く」「遅すぎる」 said as a report, not asked (2026-11-13: 「開始の速度が遅く結果分の抜けもある」 must be work; 「なぜ遅いの？」
    /// stays a question).
    static func slowReport(_ text: String) -> Bool {
        let asked = text.contains("?") || text.contains("？") || ["なぜ", "どうして", "何で", "なんで"].contains(where: text.contains)
        return !asked && ["遅く", "遅すぎ", "遅い。", "遅いね", "遅いよ", "遅れる"].contains(where: text.contains)
    }

    /// 「(何かを)しない」 said of what the app should do (2026-11-13: 「全く読み上げも翻訳も開始しない。繋いでないのと一緒」 went to
    /// the chat as a question): an action word followed by a negative, not a word list of every verb.
    /// Findings about the whole message, sent with each of its requests (2026-11-13: four requests — slowness, wording,
    /// AirPods, subtitles — each became the same fix of the same two findings, and none did what it asked).
    static let sharedFindingsHeading = "調べてわかったこと(メッセージ全体について調べたもの。この依頼に関係するものだけを使い、関係しないものは直さず、この依頼で頼まれたことを直すこと):\n"

    static func failedAction(_ text: String) -> Bool {
        text.range(of: #"(開始|起動|再生|翻訳|保存|送信|接続|読み込|表示|反映|録音|認識|聞き取|読み上げ|切り替|動作|更新|同期|通知|ログイン)"#
            + #"(が|も|は)?(し|され|でき|出来|さ)?(ない|ません|てない|ていない|なかった)"#, options: .regularExpression) != nil
            || text.range(of: #"(繋|つな|接続し)(いで|が)?(ない|ってない|っていない)の?と(一緒|同じ)"#, options: .regularExpression) != nil
    }

    /// 「まだファイルは変えないで」: work held off. A rule about what to make (「PLaMo にない欄は作らないで」「通信の中身は変えないで」)
    /// is not (2026-11-16: a rebuild request ending in such a rule was answered with a plan and nothing was made).
    static func holdsOffWork(_ text: String) -> Bool {
        text.range(of: #"(まだ|ファイル|コード|ソース|何も)[はをもに]?(何も)?(変え|作ら|触ら|いじら|書き換え|直さ)ないで"#,
                   options: .regularExpression) != nil
            || ["変えないで", "作らないで", "触らないで"].contains(text.trimmingCharacters(in: CharacterSet(charactersIn: "。.!！ 　ね")))
    }

    static func asksForWork(_ text: String) -> Bool {
        let holds = ["まだ何も", "相談", "言い直", "説明して", "教えて", "どう思う"]
        if holds.contains(where: text.contains) || holdsOffWork(text) || isContinue(text) || summarizesTalk(text) { return false }
        // Judged by sentence: what is asked as a question is talk, whatever words it holds (2026-12-07: 「エラー処理で気になる点は
        // ある？」 held 「エラー」, was taken as a bug report and sent to 「おまかせ」). Only the sentences that are not questions
        // can ask for work.
        let sentences = Self.sentences(text)
        if sentences.contains(where: isQuestionSentence) {
            let told = sentences.filter { !isQuestionSentence($0) }
            return !told.isEmpty && asksForWorkInStatements(told.joined(separator: "\n"))
        }
        return asksForWorkInStatements(text)
    }

    /// 「ここまでの話を短くまとめて」: a summary of the conversation, not work on the code (2026-12-07: it ended as a request and
    /// was sent to 「おまかせ」). 「読み上げの部分にまとめて」 (code moved together) stays work.
    static func summarizesTalk(_ text: String) -> Bool {
        text.range(of: #"(話|会話|やりとり|やり取り|返答|答え|説明|内容)を?.{0,8}(まとめて|要約して)"#, options: .regularExpression) != nil
    }

    /// The message cut into sentences, each with its own end mark (「？」 kept, so a question can be told from a statement).
    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        let pattern = try! NSRegularExpression(pattern: #"[^。!！？?\n]+[。!！？?]*"#)
        let whole = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            let sentence = text[range].trimmingCharacters(in: .whitespaces)
            if !sentence.isEmpty { found.append(sentence) }
        }
        return found
    }

    /// A sentence asked as a question: it ends in 「？」 or a question ending (「…の」「…か」「…かな」). Not a request put as one
    /// (「追加してくれる？」「直してもらえますか」) and not a suggestion (「日本語だけで良いのでは？」「…すべきじゃない？」), which ask for work.
    static func isQuestionSentence(_ sentence: String) -> Bool {
        let marked = sentence.hasSuffix("？") || sentence.hasSuffix("?")
        let body = sentence.trimmingCharacters(in: CharacterSet(charactersIn: "？?。!！ 　"))
        guard marked || body.range(of: #"(の|か|かな|かしら|っけ)$"#, options: .regularExpression) != nil else { return false }
        let request = #"(て|で)(くれ|くれる|くれない|くれます|くれません|もらえ|もらえる|もらえない|もらえます|もらえません|いただけ|いただける|いただけます|いただけません|ほしい|欲しい)(か|かな)?$"#
        let suggestion = #"(では|じゃない|じゃん|べき|べきでは|方がいい|ほうがいい|方が良い|ほうが良い)(か|かな|の)?$"#
        return body.range(of: request, options: .regularExpression) == nil
            && body.range(of: suggestion, options: .regularExpression) == nil
    }

    static func asksForWorkInStatements(_ text: String) -> Bool {
        if mentionsCrash(text) || mentionsNotWorking(text) { return true }
        // Feedback after trying the app is work too (2026-11-12: 「…が問題」「日本語だけで良いのでは？」「…できたら良いだけ
        // だよね」 went to the chat as a question, and its pictures were refused there).
        let wishes = ["問題", "良いのでは", "いいのでは", "できたら良い", "できたらいい", "すべき", "して欲しい", "してほしい",
                      "が欲しい", "がほしい", "にして", "ミス", "止まった", "おかしい"]
        if wishes.contains(where: text.contains) { return true }
        let work = ["作って", "直して", "追加して", "足して", "変えて", "消して", "つないで", "組み込んで", "書いて", "実装して",
                    "修正して", "対応して", "入れて", "作成して", "動くようにして", "できるようにして", "直してくれ", "追加してくれ"]
        return work.contains(where: text.contains) || endsAsking(text)
    }

    /// A sentence that ends as a request to do something (「…外して、…まとめて。」), whatever the verb (2026-11-18: 「翻訳の
    /// 部分からは外して、読み上げの部分にまとめて」 matched no word of the list, was answered in the chat as talk and nothing was
    /// changed). Asking to be told or shown something stays talk.
    static func endsAsking(_ text: String) -> Bool {
        let talk = ["教えて", "説明して", "答えて", "聞かせて", "出して", "考えて", "見せて", "まとめて話", "待って"]
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: "。.!！\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return sentences.contains { sentence in
            guard sentence.range(of: #"[ぁ-んァ-ヶ一-龠](て|で)(ください|下さい|くれ|ほしい|欲しい|ね|よ)?$"#,
                                 options: .regularExpression) != nil,
                  sentence.range(of: #"(ない|ず)で(ください|下さい|ね|よ)?$"#, options: .regularExpression) == nil else { return false }
            return !talk.contains { sentence.hasSuffix($0) || sentence.contains($0 + "ください") }
        }
    }
}
