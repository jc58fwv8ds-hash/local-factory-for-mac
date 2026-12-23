import Foundation

/// Whether a request is about a project that is already there (2026-12-23, the user: 似た依頼で新規が増殖しない配慮): the words
/// left when the ones every request holds are taken out, compared by pairs of letters.
public enum ProjectSimilarity {
    /// At this score a new project is not made without the user saying that it is another one.
    public static let threshold = 0.6

    /// 0 (nothing in common) to 1: the best of the project's name found in the request, and the request against the
    /// project's description and each request it was given before.
    public static func score(_ request: String, name: String, summary: String = "", requests: [String] = []) -> Double {
        let asked = pairs(request)
        let plainName = normalized(name).filter { !$0.isWhitespace }
        if plainName.count >= 3, normalized(request).filter({ !$0.isWhitespace }).contains(plainName) { return 1 }
        let named = pairs(name)
        let found = named.isEmpty ? 0 : Double(named.intersection(asked).count) / Double(named.count)
        return ([found] + ([summary] + requests).map { overlap(asked, pairs($0)) }).max() ?? 0
    }

    private static func overlap(_ one: Set<String>, _ other: Set<String>) -> Double {
        guard !one.isEmpty, !other.isEmpty else { return 0 }
        return 2 * Double(one.intersection(other).count) / Double(one.count + other.count)
    }

    /// Pairs of letters inside each word that says what it is about; a word of one letter as it is.
    static func pairs(_ text: String) -> Set<String> {
        var found = Set<String>()
        for word in words(text) {
            let letters = Array(word)
            if letters.count == 1 { found.insert(word) }
            for index in letters.indices.dropFirst() { found.insert(String(letters[(index - 1)...index])) }
        }
        return found
    }

    /// Runs of kanji, katakana and Latin letters, and hiragana only in runs long enough to be a word of its own.
    static func words(_ text: String) -> [String] {
        var plain = normalized(text)
        for word in generic { plain = plain.replacingOccurrences(of: word, with: " ") }
        let expression = try! NSRegularExpression(pattern: #"[一-龠々〆ヶ]+(?:い(?=[一-龠]))?[一-龠々]*|[ァ-ヴー]+|[a-z0-9]+|[ぁ-ん]{3,}"#)
        return expression.matches(in: plain, range: NSRange(plain.startIndex..., in: plain))
            .compactMap { Range($0.range, in: plain).map { String(plain[$0]) } }
    }

    private static func normalized(_ text: String) -> String { text.precomposedStringWithCompatibilityMapping.lowercased() }

    /// Words that say how, not what: longer ones first, since each is taken out in turn.
    private static let generic = [
        "アプリケーション", "プロジェクト", "チャット", "アプリ", "ツール", "リスト", "ノート", "メモ", "グラフ", "ボタン", "シンプル", "データ", "iphone", "ios", "スマホ",
        "できるように", "られるように", "してください", "してほしい", "して欲しい", "ください", "ほしい", "欲しい", "お願い", "という", "ような", "ための", "だけの",
        "それぞれ", "これまで", "そのまま", "できる", "られる", "れる", "したい", "しています", "します", "している", "して", "する", "した", "たい", "から", "まで", "ので", "けど",
        "じゃあ", "それで", "とりあえず", "作成", "作って", "作り", "作る", "追加", "表示", "記録", "管理", "機能", "画面", "一覧", "保存", "確認", "入力", "簡単", "便利", "毎日",
        "自分", "新しい", "新しく", "使える", "使う", "見られる", "見える", "見る", "見て", "見たい", "付けて", "名前", "直して", "変えて", "消せる", "消す"
    ].sorted { $0.count > $1.count }
}
