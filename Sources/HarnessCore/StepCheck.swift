import Foundation

/// Whether a file's change does what its step of the plan asked, before it is saved (2026-11-16: the step said 「途中結果のた
/// びに翻訳と読み上げが実行されているのを、確定した部分か区切りごとに 1 回だけにする」; the writer added only a check against the
/// very same sentence twice, the build and tests passed, and the run said 「できました」 with the real fault untouched).
public enum StepCheck {
    public static let maximumDiffCharacters = 9_000

    public static let maximumFileCharacters = 16_000

    /// The first answer and two rewrites are checked; the third that still misses the step stops the run.
    public static let maximumChecks = 3

    /// `file` is the whole file after the change (2026-11-17: shown only the diff, the check said the fallback listener was
    /// missing because it was already in the file from the step before, unchanged; the step was rewritten, came back the
    /// same, and the run stopped with 「一部を入れられませんでした」 for something that was there).
    public static func request(step: String, path: String, diff: String, file: String? = nil) -> String {
        let whole = file.map { shown(file: $0, step: step, diff: diff) } ?? ""
        return """
        あるファイルへの変更が、計画のこの段階で頼まれたことを実際にしているかを確かめてください。

        頼まれたこと(\(path)):
        \(String(step.prefix(2_000)))

        変更(- は消した行、+ は足した行):
        \(String(diff.prefix(maximumDiffCharacters)))\(whole)
        \(swipeDirectionNote(diff: diff, file: file))
        頼まれたことのうち、このファイルですべきことを、変更後のファイルが実際にしていれば(前からあって今回変えていない部分でも)、1 行目に OK とだけ書いてください。
        していないこと(名前を変えただけ、似た別のことをしただけ、コメントだけ、一部だけ)があれば、
        1 行目に MISSING: と書き、そのあとに、していないことを日本語で 1〜3 文で具体的に書いてください。
        ほかのファイルですべきこと(このファイルに無いもの)は、MISSING に含めないでください。
        """
    }

    /// For a file the writer gave back as it was. What the file has is written down first and the verdict last: with OK asked
    /// for at once, as for a change, a screen that was still the template's placeholder got it (2026-12-23, 44 steps of past runs).
    public static func unchangedRequest(step: String, path: String, file: String) -> String {
        """
        あるファイルが、計画のこの段階で頼まれたとおりの形にすでになっているかを確かめてください。ファイルはまだ変えていません。

        頼まれたこと(\(path)):
        \(String(step.prefix(2_000)))\(shown(file: file, step: step, diff: nil))

        まず、頼まれたことのうちこのファイルですべきことを一つずつ短く挙げ、それぞれについて、いまのファイルのどの行でそうなっているか、またはまだそうなっていないかを書いてください(全部で 6 行以内)。
        ほかのファイルですべきことは挙げないでください。「〜なら変える」のような条件付きのことは、いまのファイルが条件に当てはまるときだけ挙げてください。
        \(swipeDirectionNote(diff: nil, file: file))
        そのあと最後の 1 行に、すべてすでにそうなっている(または、このファイルですべきことが無い)なら OK とだけ、
        一つでもまだなら MISSING: と、まだのことを日本語で 1〜3 文で具体的に書いてください。
        """
    }

    /// SwiftUI's .swipeActions edge is the side the button appears on, the OPPOSITE of the finger's swipe direction — and
    /// a plan step is usually phrased the intuitive way round ("左にスワイプしたら削除"), not in edge terms. Left unsaid, the
    /// check itself can make this same mistake (2026-12-26, redo-26: a row's delete button was already correctly on
    /// .trailing, the check judged 「植物の行を左にスワイプしたら削除できるようにする」as still not done, and the rewrite that
    /// followed turned the untouched .leading edit button into a second delete button, losing edit entirely). Shown
    /// whenever the step's own file mentions `swipeActions` — this is a reusable convention, not specific to one app.
    static func swipeDirectionNote(diff: String?, file: String?) -> String {
        guard diff?.contains("swipeActions") == true || file?.contains("swipeActions") == true else { return "" }
        return "\n参考: .swipeActions(edge:) は指でスワイプする向きと逆の辺に出ます。"
            + "edge: .trailing は指を左にスワイプしたときに出て、edge: .leading は指を右にスワイプしたときに出ます。\n"
    }

    /// The whole file when it fits; a longer one as the functions the step or the change names (2026-11-18: 14Translate's
    /// TranslationController is 39,000 characters, the first 16,000 were shown, and the check said handleTranscript, the
    /// function the step was about, did not exist, three times over).
    /// Without a `diff` it is the file as it was before.
    static func shown(file: String, step: String, diff: String?) -> String {
        let title = diff == nil ? "いまのファイル" : "変更後のファイル"
        if file.count <= maximumFileCharacters { return "\n\n\(title)全文\(diff == nil ? "" : "(変更していない部分も含む)"):\n" + file }
        let named = NotWorkingHints.functionBodies(file).filter { name, _ in
            step.contains(name) || diff?.contains("func " + name) == true || diff?.contains(name + "(") == true
        }
        var text = "", kept: [String] = []
        for (name, body) in named {
            let block = body.joined(separator: "\n")
            guard text.count + block.count <= maximumFileCharacters else { continue }
            text += block + "\n\n"
            kept.append(name)
        }
        guard !kept.isEmpty else { return "\n\n\(title)(長いので先頭だけ):\n" + String(file.prefix(maximumFileCharacters)) }
        return "\n\n\(title)は長いので、頼まれたことと変更に関わる関数(\(kept.joined(separator: "、")))の全文だけを載せます。"
            + "ここに無い部分も、ファイルには変更せずに残っています:\n" + text
    }

    /// What the check's answer says. An answer that is neither a clear OK nor a MISSING with its reason is `.unreadable`,
    /// never a pass (2026-11-25 review: an unreadable answer was taken as OK, and the change was saved as checked).
    public enum Verdict: Equatable, Sendable {
        case ok
        case missing(String)
        case unreadable
    }

    /// `atEnd`: for `unchangedRequest`, whose verdict comes last.
    public static func verdict(from answer: String, atEnd: Bool = false) -> Verdict {
        let text = StructuredModelResponse.jsonText(from: answer).trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: "MISSING:") {
            let rest = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "*`")))
            return rest.count >= 4 ? .missing(String(rest.prefix(600))) : .unreadable
        }
        // OK alone on its line (「OK」「OK。」「**OK**」), not a word that merely starts with it.
        let lines = text.components(separatedBy: .newlines)
        let line = (atEnd ? lines.last : lines.first)?
            .trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters).union(CharacterSet(charactersIn: "*`。"))) ?? ""
        return line.uppercased() == "OK" ? .ok : .unreadable
    }

    /// What is still missing; nil when the answer says OK or cannot be read (use `verdict(from:)` to tell those apart).
    public static func missing(from answer: String) -> String? {
        if case let .missing(rest) = verdict(from: answer) { return rest }
        return nil
    }

    /// The changed lines only, for the check; lines that only moved or changed their indentation are left out
    /// (2026-11-18: a re-indented function filled the 9,000 characters the check is shown, and the real change was past them).
    public static func diffText(_ lines: [FileDiffLine]) -> String {
        func key(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces) }
        var removed: [String: Int] = [:], added: [String: Int] = [:]
        for line in lines {
            if line.kind == .removal { removed[key(line.text), default: 0] += 1 }
            if line.kind == .addition { added[key(line.text), default: 0] += 1 }
        }
        return lines.compactMap { line -> String? in
            let k = key(line.text)
            switch line.kind {
            case .addition: return removed[k, default: 0] > 0 ? nil : "+ " + line.text
            case .removal: return added[k, default: 0] > 0 ? nil : "- " + line.text
            default: return nil
            }
        }.joined(separator: "\n")
    }

    public static let feedbackMark = "前回の案は、この段階で頼まれたことの一部をしていませんでした: "

    public static func feedback(_ missing: String) -> String {
        "\n" + feedbackMark + missing + "\nそれも実際に行う形で、ファイルの全文を書き直してください。"
    }

    public static let notYetMark = "このファイルにまだ無いこと: "

    /// For a file given back as it was although the step is not in it yet; the opening is one of `WriterRetry.marks`.
    public static func unchangedFeedback(_ missing: String) -> String {
        "\n前回の案は使えませんでした(ファイルが前のままでした)。" + notYetMark + missing.replacingOccurrences(of: "\n", with: " ")
            + "\nそれを実際に行う変更を書いてください。頼まれていないことは変えないでください。"
    }

    /// What was not in the file yet, from an instruction `unchangedFeedback` was added to.
    public static func notYetNoted(in instruction: String) -> String? {
        guard let range = instruction.range(of: notYetMark, options: .backwards) else { return nil }
        return instruction[range.upperBound...].components(separatedBy: "\n").first
    }

    /// What the check said was missing, from an instruction it was added to.
    public static func missingNoted(in instruction: String) -> String? {
        guard let range = instruction.range(of: feedbackMark, options: .backwards) else { return nil }
        return instruction[range.upperBound...].components(separatedBy: "\n").first
    }
}
