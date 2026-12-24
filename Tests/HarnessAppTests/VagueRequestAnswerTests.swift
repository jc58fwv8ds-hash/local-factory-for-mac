import Foundation
import Testing
@testable import HarnessCore

/// 「1はA、2は緑で」 under the questions of a vague request.
struct VagueRequestAnswerTests {
    private static let order = VagueRequest.Question(question: "並び順はどうしますか？", options: ["水やりが近い順(いまのまま)", "名前順"])
    private static let notice = VagueRequest.Question(question: "通知は要りますか？", options: ["通知は不要", "当日の朝に出す", "遅れた時だけ出す"])
    private static let look = VagueRequest.Question(question: "どんな雰囲気にしますか？", options: ["明るい緑", "落ち着いた木目"])
    private static let asked = [order, notice, look]

    private func answer(_ text: String, _ questions: [VagueRequest.Question] = asked) -> VagueRequestAnswer? { VagueRequestAnswer(text, questions: questions) }
    /// The answers that change something, one line each.
    private func changes(_ text: String, _ questions: [VagueRequest.Question] = asked) -> [String]? {
        answer(text, questions)?.request?.components(separatedBy: "\n").filter { $0.hasPrefix("・") }
    }

    private static let byName = "・「並び順はどうしますか？」の答え: 「名前順」", morning = "・「通知は要りますか？」の答え: 「当日の朝に出す」"

    @Test(arguments: ["1はB、2はB", "1B 2B", "1: B\n2: B", "1.B, 2.B", "１はＢ、２はＢ。", "1番はB、2番はBでお願いします", "1つ目はb。2つ目はbで", "1→B 2→B", "2はB、1はB"])
    func aNumberAndALetter(_ text: String) {
        #expect(changes(text).map(Set.init) == [Self.byName, Self.morning])
        #expect(answer(text)?.kept == [])
    }

    @Test func theRequestStandsOnItsOwn() throws {
        let request = try #require(answer("1はB")?.request)
        #expect(request == "前に聞かれたことへの答えです。次のとおりに変えてください。\n" + Self.byName + "\nここに書いた以外の所は、いまのままにしてください。")
        #expect(VagueRequestAnswer.isOne(request) && !VagueRequestAnswer.isOne("並び順を変えて"))
        #expect(!VagueRequest.isVague(request))
    }

    @Test func ownWordsAndMoreThanOneLetter() {
        #expect(changes("3は青で") == ["・「どんな雰囲気にしますか？」の答え: 「青で」"])
        #expect(changes("2はBとC") == ["・「通知は要りますか？」の答え: 「当日の朝に出す」と「遅れた時だけ出す」"])
        #expect(changes("1は植物の名前順、2は前日の18時に、3はA") == ["・「並び順はどうしますか？」の答え: 「植物の名前順」", "・「通知は要りますか？」の答え: 「前日の18時に」",
                                                                  "・「どんな雰囲気にしますか？」の答え: 「明るい緑」"])
    }

    @Test func oneQuestionNeedsNoNumber() {
        for text in ["B", "Bで", "Bでお願いします。", "b", "1はB"] { #expect(changes(text, [Self.order]) == [Self.byName], "\(text)") }
        #expect(answer("B") == nil)                              // which of the three?
        #expect(answer("名前順がいい", [Self.order]) == nil)      // a message like any other
        #expect(answer("Bluetoothに対応して", [Self.order]) == nil)
    }

    @Test(arguments: ["", "1", "1はD", "2はAとD", "4はA", "1はA？", "ありがとう。1はA", "10件にして", "2つに分けて", "続けて", "1は", "Aの画面を直して"])
    func anythingElseIsNoAnswer(_ text: String) { #expect(answer(text, [Self.order, Self.notice]) == nil) }

    /// The options the live model wrote for leaving something as it is.
    @Test(arguments: ["このままでいい", "いらない（名前と残り日数だけで十分）", "いいえ、登録時のままで大丈夫（削除して再登録する）", "今は追加と水やりだけで十分", "水やりが近い順（いまのまま）でよい",
                      "全面で開く（いまのまま）", "いまの2項目（名前・間隔）で十分", "スライダーで十分", "この4段階で十分", "変更しなくても大丈夫", "数字だけで大丈夫", "通知は不要", "特にない",
                      "今この順（水やりから早い順）でいい", "4択のままでいい"])
    func leavingItAsItIsChangesNothing(_ option: String) throws {
        let question = VagueRequest.Question(question: "変えますか？", options: [option, "名前順"])
        let kept = try #require(answer("1はA", [question]))
        #expect(kept.request == nil && kept.kept == ["「変えますか？」の答え: 「\(option)」"])
        #expect(kept.keptNote == "次のことは、いまのままにします。\n・「変えますか？」の答え: 「\(option)」")
    }

    @Test(arguments: ["いまの数字のまま、大きく表示", "全体的に今のままにして、細部だけ整えたい", "名前順", "当日の朝にリマインドが欲しい", "押した行がひと瞬間色が変わるなどのアニメーションがあれば十分"])
    func aChangeIsOne(_ option: String) throws {
        let changed = try #require(answer("1はA", [VagueRequest.Question(question: "変えますか？", options: [option, "いらない"])]))
        #expect(changed.kept.isEmpty && changed.keptNote == nil && changed.request?.contains("の答え: 「\(option)」") == true)
    }

    @Test func someAreChangedAndSomeAreKept() throws {
        let both = try #require(answer("1はA、2はA、3はB"))
        #expect(both.kept.count == 2 && both.request?.contains("落ち着いた木目") == true && both.request?.contains("通知") == false)
        // Not the letter of the answer: what stands behind it decides.
        #expect(answer("1はA、2はA")?.request == nil)
    }

    // MARK: In the conversation

    private static let note = VagueRequest.note("いい感じに直して", VagueRequest.Reading(rewrites: [], questions: asked))
    private func talk(_ messages: (ConversationRole, String)...) -> [ConversationMessage] {
        messages.map { ConversationMessage(role: $0, content: $1, origin: $0 == .user ? .user : .localModel) }
    }

    @Test func theQuestionsAreReadBackFromTheNote() {
        #expect(VagueRequestAnswer.questions(in: Self.note) == Self.asked)
        #expect(VagueRequestAnswer.questions(in: VagueRequest.note("いい感じに直して", VagueRequest.nothingRead)).isEmpty)
        #expect(VagueRequestAnswer.questions(in: "手順です。\n1. 開く\n3. 閉じる").map(\.question) == ["開く"])
    }

    @Test func onlyTheLastQuestionsCanBeAnswered() {
        let starts = VagueRequestAnswer.runStarts + "必要なファイルを…"
        let asked: (ConversationRole, String) = (.assistant, Self.note), first: (ConversationRole, String) = (.user, "いい感じに直して")
        #expect(VagueRequestAnswer("1はB", conversation: []) == nil)
        #expect(VagueRequestAnswer("1はB", conversation: talk(first, (.assistant, "1. 開く\n2. 閉じる"))) == nil)
        #expect(VagueRequestAnswer("1はB", conversation: talk((.user, Self.note))) == nil)
        #expect(VagueRequestAnswer(" 1はB", conversation: talk(first, asked)) != nil)
        // The small rewrites are reported below the questions, and a talk may follow.
        #expect(VagueRequestAnswer("1はB", conversation: talk(first, asked, (.assistant, "できました。"), (.user, "通知って何？"), (.assistant, "お知らせです。"))) != nil)
        // Answered one after the other, and carried on after a stop.
        #expect(VagueRequestAnswer("2はB", conversation: talk(first, asked, (.user, "1はB"), (.assistant, starts), (.assistant, "できました。"))) != nil)
        #expect(VagueRequestAnswer("2はB", conversation: talk(first, asked, (.user, "続けて"), (.assistant, starts))) != nil)
        // Another request since then: a list of its own.
        #expect(VagueRequestAnswer("1. 検索を付ける 2. 色を緑に", conversation: talk(first, asked, (.user, "検索を付けて"), (.assistant, starts), (.assistant, "できました。"))) == nil)
        // Asked again: the later questions count.
        let later = VagueRequest.note("使いやすくして", VagueRequest.Reading(rewrites: [], questions: [Self.look]))
        #expect(VagueRequestAnswer("1はA", conversation: talk(first, asked, (.user, "使いやすくして"), (.assistant, starts), (.assistant, later)))?.request?.contains("明るい緑") == true)
    }
}
