import Foundation
import HarnessCore

/// Plan self-consistency observation (2026-12-15, sample-suite s-03): a plan whose
/// requirement prose stated one set of numeric bounds ("朝の5時から11時の手前まで")
/// while the comparison expression it wrote for itself used different numbers
/// ("hour < 12" — the lower bound dropped, the upper bound shifted). Clause coverage
/// cannot see this: it only checks that a clause is cited, not that the plan agrees
/// with itself. The Harness only observes the mismatch and hands it back to the model
/// to diagnose and reconcile (fix the expression, fix the words, or explain why the
/// difference is intentional); it never rewrites or hard-rejects the plan for this.
extension RequirementCoverage {
    public struct PlanContradiction: Sendable, Equatable {
        public let requirement: String
        /// Numbers stated in the requirement's own words (expressions removed).
        public let proseNumbers: [String]
        /// Numbers used inside comparison/range expressions in the requirement or rationale.
        public let expressionNumbers: [String]
        /// Expression numbers that appear neither in the words nor in the cited clauses.
        public let unexplainedExpressionNumbers: [String]
        /// Numbers the words state that no expression accounts for (0 excluded: it is a
        /// result value far more often than a bound, and a ">= 0" bound is trivial).
        public let droppedProseNumbers: [String]
    }

    public static func planContradictions(_ plan: RequirementCoveragePlan,
                                          clauses: [ObjectiveClause] = []) -> [PlanContradiction] {
        let clauseText = Dictionary(uniqueKeysWithValues: clauses.map { ($0.clauseID, $0.exactSourceText) })
        return plan.requirements.compactMap { item in
            let expressions = expressionNumbers(in: item.requirement + "\n" + item.rationale)
            guard !expressions.isEmpty else { return nil }
            let prose = numbers(in: removingExpressions(from: item.requirement))
            let cited = Set(item.source_clause_ids.flatMap { numbers(in: clauseText[$0] ?? "") })
            let unexplained = expressions.subtracting(prose).subtracting(cited)
            let dropped = prose.subtracting(expressions).subtracting(["0"])
            guard !unexplained.isEmpty || !dropped.isEmpty else { return nil }
            return PlanContradiction(requirement: item.requirement,
                                     proseNumbers: prose.sorted(by: numericOrder),
                                     expressionNumbers: expressions.sorted(by: numericOrder),
                                     unexplainedExpressionNumbers: unexplained.sorted(by: numericOrder),
                                     droppedProseNumbers: dropped.sorted(by: numericOrder))
        }
    }

    /// Replan feedback quoting only the plan's own words and numbers (leak-free).
    public static func planContradictionFeedback(_ contradictions: [PlanContradiction]) -> String {
        let lines = contradictions.map { c in
            "\"\(c.requirement)\" states \(c.proseNumbers) in words but its expression uses "
                + "\(c.expressionNumbers)"
                + (c.unexplainedExpressionNumbers.isEmpty ? ""
                    : "; \(c.unexplainedExpressionNumbers) appear(s) in neither the words nor the cited clauses")
                + (c.droppedProseNumbers.isEmpty ? ""
                    : "; \(c.droppedProseNumbers) from the words is/are missing from the expression")
                + "."
        }.joined(separator: " ")
        return "Your plan contradicts itself: \(lines) Re-plan so each requirement's words and the "
            + "comparison expression written for it use exactly the same numbers (state every bound the "
            + "words mention, and no bound they do not). If a difference is intentional, keep the plan "
            + "and explain why in that requirement's rationale."
    }

    // MARK: - Number extraction

    private static func numericOrder(_ a: String, _ b: String) -> Bool {
        (Double(a) ?? 0) < (Double(b) ?? 0)
    }

    private static func normalized(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            // Full-width digits and punctuation to half-width.
            if (0xFF10...0xFF19).contains(scalar.value), let half = UnicodeScalar(scalar.value - 0xFEE0) {
                scalars.append(half)
            } else if scalar.value == 0xFF0C { scalars.append(",") }
            else if scalar.value == 0xFF0E { scalars.append(".") }
            else if scalar.value == 0x2212 || scalar.value == 0xFF0D { scalars.append("-") }
            else { scalars.append(scalar) }
        }
        return String(scalars)
    }

    private static func canonical(_ raw: String) -> String? {
        guard let value = Double(raw.replacingOccurrences(of: ",", with: "")) else { return nil }
        return value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }

    private static func numbers(in text: String) -> Set<String> {
        matches(of: #"-?\d[\d,]*(?:\.\d+)?"#, in: normalized(text)).compactMap(canonical).reduce(into: Set()) { $0.insert($1) }
    }

    /// A comparison or range the plan wrote for itself: `hour < 12`, `5 <= hour`, `5..<11`, `0...23`.
    private static let expressionPattern =
        #"(?:[A-Za-z_][A-Za-z0-9_.]*\s*(?:<=|>=|==|!=|<|>)\s*-?\d[\d,]*(?:\.\d+)?)"#
        + #"|(?:-?\d[\d,]*(?:\.\d+)?\s*(?:<=|>=|==|!=|<|>)\s*[A-Za-z_][A-Za-z0-9_.]*)"#
        + #"|(?:-?\d[\d,]*(?:\.\d+)?\s*(?:\.\.<|\.\.\.)\s*-?\d[\d,]*(?:\.\d+)?)"#

    private static func expressionNumbers(in text: String) -> Set<String> {
        matches(of: expressionPattern, in: normalized(text))
            .flatMap { numbers(in: $0) }.reduce(into: Set()) { $0.insert($1) }
    }

    private static func removingExpressions(from text: String) -> String {
        let text = normalized(text)
        guard let regex = try? NSRegularExpression(pattern: expressionPattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                              withTemplate: " ")
    }

    private static func matches(of pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}
