import Foundation
import HarnessCore
import HarnessExecution

/// Invariant checks (Sakana review, 2026-12-17): the oracle is a rule the behaviour must
/// satisfy for every input, not an expected value the same model computes. The examiner
/// declares the rule (`invariant:` over `input` and `result`) and one or more seed inputs;
/// the harness mechanically mutates literal seeds to the boundary positions (empty,
/// leading/trailing/doubled separators, sign and neighbours for numbers) and runs the
/// rule over all of them. A violation is therefore found even when neither the planner's
/// example nor the examiner's own cases ever exercised that position — the shared blind
/// spot behind the s-53 false success (the trailing-dot case was named in the plan, its
/// example's expected value was wrong, and the examiner never built the case).
/// Invariants are declared by the model because only it can read the request's semantics;
/// the harness owns input generation and the verdict, which is where the blind spot was.
/// A violated invariant is confirmed by one asymmetric re-ask (does the request require
/// this rule for this input?) before it can send the builder a repair; the builder may
/// still decline, and a fix is kept only if the package tests and this check pass.
extension BatchExaminerStage {
    /// Sampling asymmetry (Sakana review): the builder proposes at temperature 0
    /// (structured output), the examiner generates cases hot so its blind spots differ,
    /// and every recomputation/confirmation call runs cold.
    static let examinerTemperature = 0.7
    static let recheckTemperature = 0.0
    /// reverifyExpectations' SECOND derivation only (chappy review 2026-12-19 (a)#1, confirmed
    /// in live data the same day: a real s-167 drop had both derivations agree on a WRONG value
    /// for `observed == 700`, where the written literal was actually correct per the task's own
    /// reference — a textbook correlated error, not an independent second opinion). Both
    /// derivations previously ran at `recheckTemperature` (0.0): at greedy decoding, the same
    /// prompt to the same model is not a meaningfully independent check, it is close to a
    /// replay of the first call. The first derivation stays cold (matches the proven single-call
    /// blind recheck below); only the confirmatory second one, which exists specifically to
    /// catch a wrong first reading, samples with real diversity.
    static let reverificationSecondOpinionTemperature = 0.5

    /// The dangerous assumptions and counterexamples the examiner must state before its
    /// test blocks (kept in the record; the blocks are expected to cover them).
    static func assumptions(_ response: String) -> [String] {
        let head = response.components(separatedBy: "###").first ?? ""
        return head.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "") }
            .filter { $0.hasPrefix("ASSUMPTION:") || $0.hasPrefix("COUNTEREXAMPLE:") }
            .prefix(6).map { $0 }
    }

    /// Boundary mutations of one seed input, as Swift literal expressions. Only plain
    /// string/integer literals are mutated; any other seed expression passes through
    /// unchanged (the examiner can list several seeds to cover structured inputs).
    static func mutatedInputs(seed: String) -> [String] {
        let seed = seed.trimmingCharacters(in: .whitespaces)
        if let content = stringLiteralContent(seed) {
            return stringMutations(content).map(swiftStringLiteral)
        }
        if let value = Int(seed.replacingOccurrences(of: "_", with: "")) {
            var seen = Set<Int>(), out: [String] = []
            for candidate in [value, 0, 1, -1, value + 1, value - 1, -value, value * 2] where seen.insert(candidate).inserted {
                out.append(String(candidate))
            }
            return out
        }
        return [seed]
    }

    /// The content of a plain `"..."` literal without interpolation, unescaped; nil otherwise.
    static func stringLiteralContent(_ seed: String) -> String? {
        guard seed.count >= 2, seed.hasPrefix("\""), seed.hasSuffix("\""), !seed.contains("\\(") else { return nil }
        var content = "", rest = Substring(seed.dropFirst().dropLast())
        while let char = rest.first {
            rest = rest.dropFirst()
            guard char == "\\" else { content.append(char); continue }
            guard let escaped = rest.first else { return nil }
            rest = rest.dropFirst()
            switch escaped {
            case "n": content.append("\n")
            case "t": content.append("\t")
            case "\"": content.append("\"")
            case "\\": content.append("\\")
            default: return nil   // an escape we do not model: do not mutate what we cannot read back
            }
        }
        return content
    }

    static func swiftStringLiteral(_ content: String) -> String {
        "\"" + content.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t") + "\""
    }

    /// Empty, the seed itself, leading/trailing/doubled separators (the separators the
    /// seed itself uses; a dot and a space when it uses none), surrounding spaces, case
    /// flips and the first character alone. Deterministic order, duplicates removed.
    static func stringMutations(_ seed: String) -> [String] {
        let separatorSet: [Character] = [".", ",", "/", "-", "_", " ", ":", ";", "|"]
        var separators = separatorSet.filter { seed.contains($0) }
        if separators.isEmpty { separators = [".", " "] }
        var candidates = [seed, ""]
        for separator in separators.prefix(3) {
            candidates += [String(separator) + seed, seed + String(separator), String(separator),
                           seed.replacingOccurrences(of: String(separator), with: String(repeating: separator, count: 2))]
        }
        candidates += [" " + seed, seed + " ", seed.uppercased(), seed.lowercased(),
                       seed.first.map(String.init) ?? seed]
        var seen = Set<String>(), out: [String] = []
        for candidate in candidates where seen.insert(candidate).inserted { out.append(candidate) }
        return Array(out.prefix(16))
    }

    /// The auxiliary confirmation of a violated invariant: not a recomputation of an
    /// expected value (there is none), only whether the request's own words require the
    /// rule for the violating input. Cold, and framed as a counterexample check so the
    /// shared reading that produced the code is not simply repeated.
    static func invariantConfirmationPrompt(objective: String, before: String, rule: String,
                                            failureDetail: String) -> String {
        """
        A developer was asked to change a Swift package:
        \(objective)

        \(before)

        An independent check found this rule violated:
        RULE: \(rule)
        \(failureDetail)

        First name the most dangerous assumption behind this rule: a reading of the request under which the rule would \
        NOT be required. Then decide from the request's words alone (and the code before the change) whether the rule \
        is required for EVERY violating input shown above. If even one shown input is outside the case the rule states \
        (for example an empty or otherwise mutated input the request treats differently), the rule as written is not \
        required. End with exactly one line:
        VERDICT: RULE_REQUIRED
        or
        VERDICT: RULE_NOT_REQUIRED
        """
    }

    static func invariantVerdict(_ answer: String) -> String {
        if answer.contains("VERDICT: RULE_REQUIRED") { return "invariant_confirmed" }
        if answer.contains("VERDICT: RULE_NOT_REQUIRED") { return "invariant_not_required" }
        return "unclear"
    }

    /// Second, orthogonal re-ask (chappy review 2026-12-20 11:26 (b)): the harness-mechanical
    /// violation above only proves the EXAMINER'S OWN Swift boolean expression evaluated false
    /// for this input; it does not prove that expression correctly implements the rule it claims
    /// to check. Live, 2026-12-20 (s-171): the examiner wrote
    /// `result == input.joined(separator: " ").replacingOccurrences(of: "  ", with: " ")`, a
    /// single-pass whitespace collapse that does not fully fold 3+ run-together spaces back to
    /// one; `justify()` itself kept word order correct, but the examiner's own comparison did
    /// not, and `invariantConfirmationPrompt` above only asks "is the rule required" — which was
    /// trivially yes, so the broken comparison passed through as a real violation. This prompt
    /// asks the orthogonal question, generically for any rule: judging directly from the concrete
    /// input/result values shown (never from the examiner's code, the same blindness the
    /// equality-side recheck already uses), is this pair actually a violation?
    static func invariantViolationIndependentCheckPrompt(rule: String, violationDetail: String) -> String {
        """
        A rule that a program's output must satisfy:
        RULE: \(rule)

        An automated check reported this input/result pair as a violation of the rule:
        \(violationDetail)

        Do not assume the check's own comparison logic is correct -- it may normalize or compare the values in a way \
        that does not match the rule as stated. Judge directly and only from the rule's words and the concrete \
        input/result values shown above: does this result actually violate the rule for this input? End with \
        exactly one line:
        VERDICT: ACTUALLY_VIOLATED
        or
        VERDICT: NOT_ACTUALLY_VIOLATED
        """
    }

    static func invariantViolationVerdict(_ answer: String) -> String {
        if answer.contains("VERDICT: ACTUALLY_VIOLATED") { return "violation_confirmed" }
        if answer.contains("VERDICT: NOT_ACTUALLY_VIOLATED") { return "violation_not_confirmed" }
        return "unclear"
    }

    /// The combined status recorded and acted on (chappy 2026-12-20 11:26 (b)#3: a rule-required
    /// verdict alone must never again reach the same confirmed status that used to send a Finding
    /// to the builder -- only required AND independently reconfirmed violations may escalate).
    /// `independentlyConfirmed` is the only status that escalates; the other three are recorded
    /// for audit but never add to `confirmed`, so an invariant whose own check code cannot be
    /// independently reconfirmed is never silently trusted on the model's say-so alone.
    static func combinedInvariantStatus(ruleVerdict: String, violationVerdict: String) -> String {
        switch (ruleVerdict, violationVerdict) {
        case ("invariant_confirmed", "violation_confirmed"): return "independentlyConfirmed"
        case ("invariant_confirmed", "violation_not_confirmed"): return "modelOnlyConfirmed"
        case ("invariant_confirmed", _): return "unverified"
        case ("invariant_not_required", _): return "rejected"
        default: return "unclear"
        }
    }
}

extension BatchExaminerStage {
    /// The measured violations of one invariant test (input and result per line), for
    /// the confirmation re-ask: judging from the first violation alone confirmed an
    /// over-broad rule on s-53 (2026-12-17) whose other violations were inputs the
    /// rule never talked about. At most six, in output order.
    static func invariantViolations(of name: String, in output: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for line in output.components(separatedBy: "\n") where line.contains("invariant violated for input")
            || line.contains("threw for input") {
            let text = line.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "↳ ", with: "")
            if seen.insert(text).inserted { out.append(text) }
            if out.count >= 6 { break }
        }
        return out.isEmpty ? [failureDetail(name, in: output)] : out
    }
}
