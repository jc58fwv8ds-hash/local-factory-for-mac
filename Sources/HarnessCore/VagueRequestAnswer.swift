import Foundation

/// 「1はA、2は緑で」: the answers to the questions of a vague request, made into a request that stands on its own.
public struct VagueRequestAnswer: Equatable, Sendable {
    /// What is to be changed; nil when every answer leaves the app as it is.
    public let request: String?
    /// The questions whose answer leaves something as it is, with that answer.
    public let kept: [String]

    /// How the message begins under which a run starts.
    public static let runStarts = "おまかせで進めます。"
    private static let opening = "前に聞かれたことへの答えです。"

    /// Made of such answers: what it holds are the app's own questions, not a report of trouble or a list of requests.
    public static func isOne(_ request: String) -> Bool { request.hasPrefix(opening) }

    /// What is told about them.
    public var keptNote: String? {
        kept.isEmpty ? nil : "次のことは、いまのままにします。\n" + kept.map { "・" + $0 }.joined(separator: "\n")
    }

    /// Nil when the message is not an answer to the questions asked last.
    public init?(_ typed: String, conversation: [ConversationMessage]) {
        // Asked at every key pressed: an answer begins with its number or its letter.
        guard let first = Self.halfWidth(typed).first(where: { !$0.isWhitespace }), "123456789ABCabc".contains(first),
              let asked = conversation.lastIndex(where: { $0.role == .assistant && $0.content.contains(VagueRequest.footer) }) else { return nil }
        let questions = Self.questions(in: conversation[asked].content)
        // Another request begun since then: 「1. … 2. …」 is a list of its own.
        for place in conversation.indices.dropFirst(asked + 1) where conversation[place].content.contains(Self.runStarts) {
            let before = conversation[place - 1]
            guard before.role != .user || before.content.range(of: "^(続|進めて|やって|お願い)", options: .regularExpression) != nil
                    || Self(before.content, questions: questions) != nil else { return nil }
        }
        self.init(typed, questions: questions)
    }

    init?(_ typed: String, questions: [VagueRequest.Question]) {
        let text = Self.halfWidth(typed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !questions.isEmpty, !text.hasSuffix("?") else { return nil }
        var answers: [(question: VagueRequest.Question, words: String)] = []
        for (number, words) in Self.parts(of: text) ?? (questions.count == 1 ? [(1, text.trimmingCharacters(in: Self.edges))] : []) {
            guard questions.indices.contains(number - 1), !words.isEmpty, case let question = questions[number - 1] else { return nil }
            if let chosen = Self.letters(words) {
                guard chosen.allSatisfy(question.options.indices.contains) else { return nil }
                answers.append((question, chosen.map { question.options[$0] }.joined(separator: "」と「")))
            } else {
                // One question may be answered by its letter alone; any other sentence is a new message.
                guard Self.parts(of: text) != nil else { return nil }
                answers.append((question, words))
            }
        }
        guard !answers.isEmpty else { return nil }
        let changing = answers.filter { !Self.leavesAsItIs($0.words) }
        kept = answers.filter { Self.leavesAsItIs($0.words) }.map { "「\($0.question.question)」の答え: 「\($0.words)」" }
        request = changing.isEmpty ? nil : ([Self.opening + "次のとおりに変えてください。"]
            + changing.map { "・「\($0.question.question)」の答え: 「\($0.words)」" } + ["ここに書いた以外の所は、いまのままにしてください。"]).joined(separator: "\n")
    }

    /// Read back from the note, so that they can be answered after a restart as well.
    static func questions(in note: String) -> [VagueRequest.Question] {
        var found: [(question: String, options: [String])] = []
        for line in note.components(separatedBy: "\n") {
            if let asked = SmallRewrite.groups(#"^([1-3])\. (.+)$"#, line), asked[0] == String(found.count + 1) { found.append((asked[1], [])) }
            else if !found.isEmpty, let option = SmallRewrite.groups(#"^　[A-C]: (.+)$"#, line) { found[found.count - 1].options.append(option[0]) }
        }
        return found.map { VagueRequest.Question(question: $0.question, options: $0.options) }
    }

    /// The message cut at its numbers; nil when it does not begin with one that is followed by an answer.
    private static func parts(of text: String) -> [(number: Int, words: String)]? {
        let pattern = #"(?:^|(?<=[、,。.\s]))([1-9])(?:番目?|つ目)?\s*(?:(?:は|が|:|=|→|\.)\s*|(?=[A-Ca-c](?![A-Za-z])))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let whole = text as NSString, matches = regex.matches(in: text, range: NSRange(location: 0, length: whole.length))
        guard matches.first?.range.location == 0 else { return nil }
        return matches.enumerated().map { index, match in
            let start = match.range.upperBound, end = index + 1 < matches.count ? matches[index + 1].range.location : whole.length
            return (Int(whole.substring(with: match.range(at: 1))) ?? 0,
                    whole.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: edges))
        }
    }

    private static let edges = CharacterSet(charactersIn: "、,。. 　\n")

    /// 「A」「AとB」「Bでお願いします」 as places in the options, also of one that is not there.
    private static func letters(_ words: String) -> [Int]? {
        let ending = #"(?:(?:で|が|に|を)?(?:お願い(?:します)?|いい|良い|よい|して|選びます)?(?:です|ください|下さい|ね)?)"#
        guard words.range(of: #"^[A-Fa-f](?:\s*(?:と|、|・|,|\+|&)\s*[A-Fa-f])*"# + ending + "$", options: .regularExpression) != nil else { return nil }
        return words.uppercased().unicodeScalars.filter { ("A"..."F").contains($0) }.map { Int($0.value) - 65 }
    }

    private static func leavesAsItIs(_ words: String) -> Bool {
        words.range(of: #"^(特にな|なし|いいえ|いらな|不要)|(こ|そ|いま|今)のまま(で|$|[（(）)])|のままで|そのまますぐ|(いま|今)と同じ|"#
                        + #"(いま|今)(の|この)[^、]{0,24}(十分|でいい|でよい)|で(十分|大丈夫)(です)?$|しなくても|は(いらない|不要)|不要$"#,
                    options: .regularExpression) != nil
    }

    private static func halfWidth(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { (0xFF01...0xFF5E).contains($0.value) ? Unicode.Scalar($0.value - 0xFEE0)! : $0 }))
    }
}
