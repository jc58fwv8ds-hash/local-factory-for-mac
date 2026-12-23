import Foundation

/// From the measured taste to a request that another model can carry out: values, not the picture's words.
extension DesignTaste {
    /// A picture given as a model for the look (「このサイトのデザインの雰囲気を取り入れて」「この資料みたいな配色にして」), not a
    /// screenshot of the app itself with something to mend on it.
    public static func isAsked(_ request: String) -> Bool {
        let source = "(サイト|ページ|資料|冊子|本|雑誌|ポスター|チラシ|パンフレット|PDF|画像|写真|スクショ|スクリーンショット|参考|見本|お手本)"
        let look = "(デザイン|雰囲気|テイスト|見た目|外観|トーン|配色|色使い|スタイル|世界観)"
        let take = "(取り入れ|取り込|寄せ|合わせ|近づけ|近付け|まね|真似|参考|写し|揃え|そろえ|みたい|っぽ|のよう|風に|に(して|したい|変えて))"
        return [look + "を?参考に", "参考に[^。\\n]{0,20}" + look,
                "(雰囲気|テイスト|世界観)[^。\\n]{0,20}(取り入れ|取り込|寄せ|合わせ|近づけ|近付け|まね|真似)",
                "(この|こういう|こんな|こういった|その)(感じの)?" + look + "(を取り入れ|に寄せ|に近づけ|に近付け|をまね|を真似)",
                source + "[^。\\n]{0,12}" + look + "[^。\\n]{0,20}" + take,
                source + "(みたい|っぽ|のよう|風)[^。\\n]{0,15}(" + look + "|して|したい)"]
            .contains { request.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// One taste out of several pictures of the same thing: the pages of a document do not all show a frame or a button.
    static func merged(_ tastes: [DesignTaste]) -> DesignTaste? {
        // The ground most of them have, and what is told from the first that has it.
        guard var taste = tastes.max(by: { one, other in shared(one, tastes) < shared(other, tastes) }) else { return nil }
        let like = [taste] + tastes.filter { $0 != taste && $0.ground.difference(taste.ground) <= 4 }
        for other in like {
            taste.text = taste.text ?? other.text
            taste.frame = taste.frame ?? other.frame
            taste.block = taste.block ?? other.block
            taste.letters = taste.letters ?? other.letters
            taste.isCentered = taste.isCentered ?? other.isCentered
            if taste.accent == nil { (taste.accent, taste.accentShare) = (other.accent, other.accentShare) }
        }
        // A cover's title or a column in the middle of a page is not the rule.
        taste.headingRatio = like.compactMap(\.headingRatio).min()
        taste.margin = like.compactMap(\.margin).min()
        return taste
    }

    private static func shared(_ taste: DesignTaste, _ all: [DesignTaste]) -> Int { all.filter { $0.ground.difference(taste.ground) <= 4 }.count }

    public static func measure(_ pictures: [(data: Data, lines: [VisualRecognizedLine])]) -> DesignTaste? {
        merged(pictures.compactMap { measure(data: $0.data, lines: $0.lines) })
    }

    /// The rules one by one, for the person and for the request.
    public var rules: [String] {
        let letters = letters.map { ($0.isSerif ? "明朝体" : "ゴシック体") + "。" + ($0.isHeadingBold ? "見出しは太字" + ($0.isBodyBold ? "、本文も太字" : "、本文は普通の太さ") : "見出しも本文も太字にしない") }
        return [
            "地の色: \(ground.hex)",
            text.map { "文字の色: \($0.hex)" },
            letters.map { "書体: \($0)。見出しの大きさは本文の \(Self.number(headingSize / 17)) 倍" },
            frame.map { frame in
                "カード(内容を囲む枠): 面 \(frame.face.hex)、" + (frame.line.map { "線 \($0.hex) \(Self.number(frame.lineWidth)) pt、" } ?? "線なし、")
                    + "角の丸み \(Self.number(frame.radius.rounded())) pt、内側の余白 \(Self.number(inset)) pt、影\(frame.hasShadow ? "あり" : "なし")"
            },
            block.map { "目立つボタン: 面 \($0.face.hex)、文字 \($0.text.hex)、角の丸みは" + ($0.radiusShare > 0.4 ? "両端が半円" : "高さの \(Int(($0.radiusShare * 100).rounded())) %") },
            accent.map { "差し色: \($0.hex)(小さな面だけに使う)" },
            margin.map { _ in "画面の左右の余白: \(Self.number(sideMargin)) pt" },
            isCentered.map { "並べ方: 見出しと説明の文章は" + ($0 ? "中央揃え" : "左揃え") + "(行の中の並びと入力欄はそのまま)" },
        ].compactMap { $0 }
    }

    /// What goes with the person's request instead of a description of the picture.
    public func request(projectAt root: URL) -> String {
        request(usesSwiftUI: SwiftOutline.iPhoneFiles(under: root).contains { $0.text.contains("import SwiftUI") })
    }

    /// `usesSwiftUI`: with a file to copy, so that every file of the plan uses the same names and values.
    func request(usesSwiftUI: Bool) -> String {
        let rules = Self.rulesMark + "(この値をそのまま使う。画像にある文章・名前・ロゴ・絵は使わない):\n" + rules.map { "- " + $0 }.joined(separator: "\n")
        let limits = """
        守ること: 画面の部品の種類(List、Form、Slider、Button など)、文言、並び順、操作(スワイプ、確認の質問、削除)、画面の数、保存するデータは前と同じにする。警告の赤い文字は赤のまま残す。
        """
        guard usesSwiftUI else { return rules + "\n\n" + limits }
        return """
        \(rules)

        \(limits)

        進め方: まず Look.swift を、アプリの画面のファイルと同じフォルダに、下の内容そのままで作る(前からあれば、この内容に書き直す)。次に、画面のファイルそれぞれを、下の「使い方」のとおりに変える。ほかの新しいファイルは作らない。
        使い方:
        \(usage.map { "- " + $0 }.joined(separator: "\n"))

        \(Self.lookFileMark)
        \(lookFile)
        """
    }

    /// All are looked for in a request, to tell what a file has to follow.
    static let rulesMark = "参考の画像を測って得た見た目の規則", lookFileMark = "Look.swift の内容:", noBold = ".bold() は外す"

    private var usage: [String] {
        [
            "どの画面にも(シートで開く画面にも)、.navigationTitle が付いている部品(List、Form、Group、VStack など)に .lookScreen() を付ける。NavigationStack の外側には付けない。",
            frame == nil ? nil : "一覧の 1 件や、まとまりを囲む枠: 今の .padding()、.background(…)、.cornerRadius、.clipShape、.shadow を外して、代わりに .lookCard() を付ける(List の行の地と区切り線もこれで消える)。.swipeActions などはそのまま残す。",
            "目立つボタン: 今の .buttonStyle(.borderedProminent) などを外して、代わりに .lookButton() を付ける。",
            "文字の .font(…) は Look.heading(見出し・名前)、Look.bodyText(本文)、Look.small(補足) のどれかに置き換える。" + (letters?.isHeadingBold == true ? "" : Self.noBold + "。"),
            accent == nil ? "緑や青などの色で目立たせてある文字は、色を外して文字の色にする(警告の赤は残す)。"
                : "数や状態を示す小さな文字で、今は緑や青などの色で目立たせてあるもの: その色を外して、代わりに .lookTag() を付ける(警告の赤は残す)。",
        ].compactMap { $0 }
    }

    // MARK: - Fitted to a phone

    /// Points of a heading beside 17 of the body: a poster's title is no measure for a list.
    var headingSize: Double { (17 * min(1.65, max(1.2, headingRatio ?? 1.4))).rounded() }
    var inset: Double { min(24, max(12, frame?.inset ?? 16)).rounded() }
    var sideMargin: Double { min(32, max(16, (margin ?? 0) * 390)).rounded() }

    static func number(_ value: Double) -> String {
        let tenth = (value * 10).rounded() / 10
        return tenth == tenth.rounded() ? String(Int(tenth)) : String(tenth)
    }
}
