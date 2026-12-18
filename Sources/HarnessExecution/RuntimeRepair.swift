import Foundation
import CryptoKit
import HarnessCore

public enum RuntimeRepair {
    /// Decoded final contents, sorted by path: independent of JSON order/edit primitive.
    public static func fingerprint(_ proposals: [FileChangeProposal]) -> String {
        let rows = proposals.sorted { $0.relativePath < $1.relativePath }.map {
            [$0.relativePath, $0.originalContent, $0.proposedContent]
        }
        let data = try! JSONEncoder().encode(rows)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    /// Tokens of the lines a proposal actually changes (added + removed), with full-line
    /// comments and whitespace normalised away. Comparing whole files would call every
    /// small edit a duplicate, because most of a file never changes.
    public static func changedTokens(_ proposals: [FileChangeProposal]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for proposal in proposals {
            let before = Set(proposal.originalContent.components(separatedBy: "\n").map(normalisedLine))
            let after = Set(proposal.proposedContent.components(separatedBy: "\n").map(normalisedLine))
            for line in after.symmetricDifference(before) where !line.isEmpty && !line.hasPrefix("//") {
                for token in tokens(of: line) {
                    counts[proposal.relativePath + "\u{0}" + token, default: 0] += 1
                }
            }
        }
        return counts
    }

    /// Identifiers/numbers as words, every other non-space character as its own token,
    /// so `>` and `>=` (or 30 and 31) never tokenise to the same change.
    static func tokens(of line: String) -> [String] {
        var result: [String] = [], word = ""
        for character in line {
            if character.isLetter || character.isNumber || character == "_" {
                word.append(character)
            } else {
                if !word.isEmpty { result.append(word); word = "" }
                if character != " " { result.append(String(character)) }
            }
        }
        if !word.isEmpty { result.append(word) }
        return result
    }

    static func normalisedLine(_ line: String) -> String {
        line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
    }

    /// Multiset Jaccard similarity (0...1) of two proposals' changed lines.
    /// 1 means the same change modulo comments, whitespace and line order.
    public static func changeSimilarity(_ a: [FileChangeProposal], _ b: [FileChangeProposal]) -> Double {
        let (x, y) = (changedTokens(a), changedTokens(b))
        if x.isEmpty && y.isEmpty { return 1 }
        var intersection = 0, union = 0
        for key in Set(x.keys).union(y.keys) {
            intersection += min(x[key] ?? 0, y[key] ?? 0)
            union += max(x[key] ?? 0, y[key] ?? 0)
        }
        return union == 0 ? 1 : Double(intersection) / Double(union)
    }

    /// A replan/repair that resubmits the rejected change with only cosmetic edits
    /// (comments, whitespace, reordering) is the same attempt, not a new one
    /// (chappy review 2026-12-18: blind replans repeated the same logic in new words).
    /// The threshold stays high so a genuine one-line boundary fix still counts as new.
    public static let nearDuplicateThreshold = 0.95
    public static func isNearDuplicate(_ a: [FileChangeProposal], _ b: [FileChangeProposal]) -> Bool {
        guard Set(a.map(\.relativePath)) == Set(b.map(\.relativePath)),
              changeSimilarity(a, b) >= nearDuplicateThreshold else { return false }
        // A differing number or operator is a real (if small) fix attempt — a boundary
        // tweak must never be rejected as a repeat. Only identifier-level rewording of
        // the same change counts as a duplicate.
        let (x, y) = (changedTokens(a), changedTokens(b))
        for key in Set(x.keys).union(y.keys) where (x[key] ?? 0) != (y[key] ?? 0) {
            let token = key.split(separator: "\u{0}").last.map(String.init) ?? ""
            if token.allSatisfy({ $0.isNumber }) || token.count == 1 && !(token.first?.isLetter ?? false) {
                return false
            }
        }
        return true
    }
    /// Deliberately accepts no raw output, stack, assertion or hidden-test source.
    public static func feedback(verdict: VerificationAdjudication.Verdict, diff: String) -> String {
        """
        Runtime-guided repair: compilation passed but verification failed.
        Classification: \(verdict.kind.rawValue)
        process started: \(verdict.processStarted)
        Termination: \(verdict.terminationType)
        Isolation denial: \(verdict.isolationDenial)
        \(verdict.kind == .timeout
            ? "Execution did not finish and had to be interrupted. Check every loop and recursion in your change: "
              + "a condition that cannot become false, a counter moving away from its bound, or a missing base case "
              + "hangs forever. Rewrite the control flow so termination is obvious from the code."
            : "No specific cause is inferred. Reconsider your own implementation against the accepted plan.")
        The previous edit has been rolled back. Return a new complete proposal against the original source.
        Do not request additional files or broaden editable scope.
        Your previous diff:
        \(diff)
        """
    }
}
