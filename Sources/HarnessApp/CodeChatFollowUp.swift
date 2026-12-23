import Foundation
import HarnessCore

/// A short code-chat message that points back at what came before — 「その案で作って」「それでお願い」「今の方向で進めて」 —
/// planned together with the request and the answer it points at (2026-11-16: 「その案で作って」 was planned from those
/// words alone, and the files were rewritten for a purpose nobody had asked for).
enum CodeChatFollowUp {
    static let maximumAnswerCharacters = 3_000
    static let maximumRequestCharacters = 3_000

    static func pointsBack(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count <= 60 else { return false }
        return cleaned.range(of: #"(その|この|今の|さっきの|前の|上の|いまの)(案|方向|方針|内容|計画|設計|通り|とおり|形|やり方)"#,
                             options: .regularExpression) != nil
            || cleaned.range(of: #"^(それ|これ|それら|そちら)(で|を|に)"#, options: .regularExpression) != nil
    }

    /// In a chat the short words that only say 「go」 point back too: 「じゃあ作って」「お願い」「進めて」 after talking it over
    /// (2026-12-23, AUTOPILOT from a chat). In a project's own chat 「進めて」 carries on with its last request instead.
    static func pointsBackInChat(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return pointsBack(cleaned) || CodeChatIntent.isContinue(cleaned) || cleaned.range(
            of: #"^(じゃあ?|では|それじゃあ?|それでは|うん|はい|よし|OK|ok|オッケー)?[、,。\s]*(お願い(します)?|頼む|(作って|つくって|進めて|やって|始めて|作成して)(ください|下さい|ほしい|欲しい|みて|くれ|ね|よ)?)[。.!！\s]*$"#,
            options: .regularExpression) != nil
    }

    /// What the conversation is about, for a name: the last request that says what to make, or the last one of any kind.
    static func subject(of conversation: [ConversationMessage]) -> String? {
        let asked = conversation.filter { $0.role == .user && $0.origin == .user && !pointsBackInChat($0.content) }.map(\.content)
        return asked.last { $0.range(of: "アプリ|ツール|ゲーム|(を|が)(作|つく|欲し|ほし)", options: .regularExpression) != nil } ?? asked.last
    }

    /// The request a message is: itself, or the earlier one it points back at.
    static func asked(_ text: String, conversation: [ConversationMessage],
                      pointing pointsBack: (String) -> Bool = CodeChatFollowUp.pointsBack) -> String {
        guard pointsBack(text) else { return text }
        return conversation.last { $0.role == .user && $0.origin == .user && !pointsBack($0.content) }?.content ?? text
    }

    /// The text to plan from, or nil when the message stands on its own.
    static func request(_ text: String, conversation: [ConversationMessage],
                        pointing pointsBack: (String) -> Bool = CodeChatFollowUp.pointsBack) -> String? {
        guard pointsBack(text) else { return nil }
        // The last thing the user asked for, and what was answered after it.
        // An earlier 「その案で作って」 is skipped: it points at the same request (2026-11-16: sent again after a stopped run).
        guard let askedIndex = conversation.lastIndex(where: {
            $0.role == .user && $0.origin == .user && !pointsBack($0.content)
        }) else { return nil }
        let asked = conversation[askedIndex].content.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = conversation[(askedIndex + 1)...]
            .filter { $0.role == .assistant }
            .map(\.content)
            .max { $0.count < $1.count }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !asked.isEmpty || !answer.isEmpty else { return nil }
        var parts = [text]
        if !asked.isEmpty {
            parts.append("この言葉が指している、前の依頼(ユーザーが書いたもの。具体的な値・一覧はこのとおりに使う):\n"
                + String(asked.prefix(maximumRequestCharacters)))
        }
        if !answer.isEmpty {
            parts.append("その依頼への案(Factory が返したもの。ユーザーが良いと言ったのはこの案):\n"
                + String(answer.prefix(maximumAnswerCharacters)))
        }
        return parts.joined(separator: "\n\n")
    }
}
