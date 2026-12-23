import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: what the sheet 「書き込み先を選ぶ」 proposes for a new project, and when it says that one is already there.
struct ProjectNameSuggestionTests {
    @Test(arguments: [
        ("買い物リストのアプリを作って", "買い物リスト", "KaimonoRisuto"),
        ("毎日の体重を記録してグラフで見られるアプリを作って。日付も入れて", "毎日の体重を記録", "MainichiTaijuuKiroku"),
        ("『ことりメモ』という名前のメモアプリを作って", "ことりメモ", nil),
        ("Kotori Memoというアプリを作って", "Kotori Memo", "KotoriMemo"),
        ("名前は「そらいろ」で、天気のアプリを作って", "そらいろ", nil),
        ("じゃあ、iPhoneで使える家計簿アプリを作ってほしい", "家計簿", nil),
        ("お願い", ProjectNameSuggestion.fallback, "NewApp")
    ] as [(String, String, String?)])
    func aNameIsTakenFromTheRequest(request: String, name: String, folder: String?) {
        let made = ProjectNameSuggestion.displayName(from: request)
        #expect(made == name)
        if let folder { #expect(ProjectNameSuggestion.folderName(from: made) == folder) }
    }

    /// Whatever is written, the name has something in it and the folder is one Xcode takes.
    @Test(arguments: ["", "。。。", "🙂🙂", "a", "7", "/../../etc を作って", "『/』というアプリを作って", "１２３のアプリ", String(repeating: "とても長い", count: 60) + "アプリを作って"])
    func anyRequestGivesNamesThatCanBeUsed(request: String) {
        let name = ProjectNameSuggestion.displayName(from: request)
        #expect(ProjectDraft(name: name, summary: "").isValid)
        #expect(!name.contains("/"))
        #expect(ProjectNameSuggestion.folderName(from: name).range(of: "^[A-Za-z][A-Za-z0-9]{2,39}$", options: .regularExpression) != nil,
                "\(name) → \(ProjectNameSuggestion.folderName(from: name))")
    }

    @Test func aTakenNameGetsANumber() {
        #expect(ProjectNameSuggestion.displayName(from: "買い物リストのアプリを作って", avoiding: ["買い物リスト", "買い物リスト 2"]) == "買い物リスト 3")
        #expect(ProjectNameSuggestion.folderName(from: "買い物リスト", isTaken: { $0 == "KaimonoRisuto" }) == "KaimonoRisuto2")
    }

    @Test(arguments: [
        ("お買い物リストを作って", "買い物リスト", "", true),
        ("体重のグラフを大きくして", "体重を記録するアプリ", "毎日の体重を記録する", true),
        ("ポモドーロのタイマーを作って", "ポモドーロタイマー", "25分と5分を繰り返す", true),
        ("リアルタイムで翻訳するアプリを作って", "14Translate", "英語をリアルタイムで翻訳して読み上げるアプリ", true),
        ("歩数を記録するアプリを作って", "体重を記録するアプリ", "体重を記録するアプリを作って", false),
        ("会議メモのアプリを作って", "料理メモ", "", false),
        ("天気を表示するアプリを作って", "リアルタイム翻訳", "英語を聞いて日本語にする", false),
        ("旅行の持ち物を確認するアプリ", "旅行の日程", "旅行の予定を並べるアプリ", false)
    ])
    func theSameThingIsTellableFromAnother(request: String, name: String, summary: String, isSimilar: Bool) {
        #expect((ProjectSimilarity.score(request, name: name, summary: summary) >= ProjectSimilarity.threshold) == isSimilar)
    }

    /// A library saved before a chat remembered its project loads as it was.
    @Test func aRecordWithoutTheChatsProjectStillLoads() throws {
        var record = ProjectRecord(project: .starter)
        record.autopilotProjectID = UUID()
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        #expect(try decoder.decode(ProjectRecord.self, from: encoder.encode(record)).autopilotProjectID == record.autopilotProjectID)
        var values = try #require(JSONSerialization.jsonObject(with: encoder.encode(record)) as? [String: Any])
        values["autopilotProjectID"] = nil
        let old = try decoder.decode(ProjectRecord.self, from: JSONSerialization.data(withJSONObject: values))
        #expect(old.autopilotProjectID == nil && old.id == record.id)
    }
}
