import Foundation

/// The name of a new project, made from the request typed in a chat (2026-12-23, the user: 新規は名前(依頼文から自動生成・編集可)).
/// By rule, not by a model: it is there the moment the sheet opens, and the user can write another over it.
public enum ProjectNameSuggestion {
    public static let fallback = "新しいアプリ"
    static let longest = 20
    static let longestFolder = 30

    /// 「買い物リストのアプリを作って」 → 「買い物リスト」. A name already in use gets a number: 「買い物リスト 2」.
    public static func displayName(from request: String, avoiding taken: [String] = []) -> String {
        let name = called(request) ?? sentences(request).lazy.compactMap(phrase).first ?? fallback
        let used = Set(taken.map(key))
        guard used.contains(key(name)) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !used.contains(key($0)) } ?? name
    }

    /// The folder, target and bundle identifier's last part: a name in Latin letters that Xcode takes. Japanese is written
    /// as it is read (「買い物リスト」 → 「KaimonoRisuto」), so two projects do not both become 「MyApp」.
    public static func folderName(from name: String, isTaken: (String) -> Bool = { _ in false }) -> String {
        let letters = name.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let latin = letters.allSatisfy(\.isASCII) ? name : reading(name.replacingOccurrences(of: fallback, with: "New App"))
        let base = String(AppleAppProductName.suggested(from: latin).prefix(longestFolder))
        return ([base] + (2...99).map { "\(base)\($0)" }).first { !isTaken($0) } ?? base
    }

    /// Two names that a person would read as the same one.
    public static func isSame(_ one: String, _ other: String) -> Bool { key(one) == key(other) }

    private static func key(_ name: String) -> String {
        name.precomposedStringWithCompatibilityMapping.lowercased().filter { !$0.isWhitespace }
    }

    // MARK: - From the request

    /// The name the request itself gives: 「『ことりメモ』というアプリ」「名前は『ことりメモ』」「Kotori というアプリ」.
    private static func called(_ request: String) -> String? {
        let patterns = [#"[「『"“]([^」』"”\n]{1,30})[」』"”]\s*(?:という|っていう|って名前|と(?:いう)?名付け)"#,
                        #"名前は\s*[「『"“]([^」』"”\n]{1,30})[」』"”]"#,
                        #"名前は\s*([^「『"“」』。、\n]{1,20}?)\s*(?:で(?:お願い|いい|よろしく|$)|に(?:して|しよう)|です|が(?:いい|良い))"#,
                        #"(?:^|[。、\n])\s*([^。、\n「『]{2,20}?)\s*(?:という名前|という(?:アプリ|ツール|ゲーム)|っていう(?:アプリ|ツール|ゲーム))"#]
        let text = without(openings, request)
        return patterns.lazy.compactMap { firstGroup(of: $0, in: text) }.map(cleaned).first { !$0.isEmpty }
    }

    /// What one sentence asks to have made, without the asking.
    private static func phrase(_ sentence: String) -> String? {
        var text = without(platform, without(openings, sentence))
        var needsApp = false, isTold = false
        if let app = text.range(of: #"\s*(iPhone|iOS|スマホ)?\s*(アプリケーション|アプリ)"#, options: .regularExpression) {
            text = String(text[..<app.lowerBound])
            // 「体重を記録する」 is no name without its 「アプリ」; 「英単語帳」 is.
            needsApp = !text.hasSuffix("の") && text.last.map(isHiragana) == true
            let short = without(modifiers, text)
            if short != text { text = short; needsApp = text.last.map { "うくぐすつぬぶむる".contains($0) } == true }
            if text.hasSuffix("の") { text.removeLast() }
        } else if let ask = text.range(of: #"(?:(?:を|が|も)\s*(?:新しく)?(?:作|つく|開発|実装|用意|欲し|ほし|お願い)|(?:作って|つくって|作りたい|お願い|欲しい|ほしい)).*$"#,
                                       options: .regularExpression) {
            text = String(text[..<ask.lowerBound])
        } else {
            isTold = true
        }
        text = cleaned(text)
        guard text.count >= 2 else { return nil }
        if needsApp, !text.contains("、"), text.count + 3 <= longest { return text + "アプリ" }
        return isTold || text.contains("、") || text.count > longest || needsApp ? shortened(text) : text
    }

    /// What a long phrase is about: 「毎日の体重を記録してグラフで見られる」 → 「毎日の体重を記録」, or what comes before its first particle.
    private static func shortened(_ text: String) -> String {
        let heads = [#"^(.{2,20}?)(?:して|した|する)"#, #"^(.{2,20}?)(?:を|が|で|は|に)"#]
        let head = heads.lazy.compactMap { firstGroup(of: $0, in: text) }.first { !$0.contains("、") }
        return cleaned(head ?? String((text.split(separator: "、").first ?? Substring(text)).prefix(longest)))
    }

    private static let openings = #"^(?:(?:それじゃあ?|それでは|じゃあ?|では|えっと|ええと|まず|とりあえず|こんにちは|すみません|すいません|新しく|新しい)[、,\s]*)+"#
    private static let platform = #"(?:iPhone|iphone|iOS|アイフォン|スマホ)(?:用の|向けの|で使える|で動く|で使う|の)\s*"#
    private static let modifiers = #"(?:(?:する)?ための|だけの|ような|みたいな|用の|向けの|(?:だけの)?(?:簡単|かんたん|シンプル|便利|ちょっとした)な)+$"#

    private static func without(_ pattern: String, _ text: String) -> String {
        text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
    }

    private static func cleaned(_ text: String) -> String {
        String(text.filter { !"/:\\\"「」『』".contains($0) }.prefix(60))
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "、。,.・!！?？")))
    }

    private static func sentences(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "。!！?？\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func isHiragana(_ character: Character) -> Bool { ("ぁ"..."ん").contains(character) }

    private static func firstGroup(of pattern: String, in text: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    /// How the name is read, in Latin letters, a space between words: without its particles, and as many words as fit.
    private static func reading(_ name: String) -> String {
        let text = name as NSString
        let tokenizer = CFStringTokenizerCreate(nil, text, CFRange(location: 0, length: text.length),
                                                kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale)
        var words: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let place = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let word = text.substring(with: NSRange(location: place.location, length: place.length))
            if word == "アプリ" || word.count == 1 && word.allSatisfy(isHiragana) { continue }
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            words.append((latin ?? "").folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")))
            if words.count > 1, words.joined().count > longestFolder { words.removeLast(); break }
        }
        return words.joined(separator: " ")
    }
}
