import Foundation
import HarnessCore
import HarnessExecution

/// Structured diagnosis between examiner detection and builder repair
/// (chappy review 2026-12-18: detection worked, repair did not — the finding
/// reached the builder as prose, the builder's cause was free text, and what
/// changed between rounds was never recorded). The harness structures only
/// measured facts (expression / expected / observed); the cause itself stays
/// the model's to state, in fixed fields the next round can be checked against.
enum ExaminerRepairDiagnosis {
    struct Entry: Equatable {
        let test: String; let kind: String
        let expression: String; let expected: String; let observed: String
    }

    /// Measured finding as structured lines, one block per confirmed failure.
    static func structuredBlock(entries: [Entry], invariantRules: [(test: String, rule: String, violations: [String])]) -> String {
        var lines = ["Structured finding (measured by an independent test; the expected values were "
            + "recomputed blind and confirmed):"]
        for entry in entries {
            lines += ["- test: \(entry.test)", "  kind: \(entry.kind)",
                      "  expression: \(entry.expression)", "  expected: \(entry.expected)",
                      "  observed: \(entry.observed)",
                      "  verification: independent scenario test, blind-recomputed"]
        }
        for invariant in invariantRules {
            lines += ["- test: \(invariant.test)", "  kind: invariant",
                      "  rule: \(invariant.rule)"]
            lines += invariant.violations.map { "  violation: \($0)" }
            lines.append("  verification: harness-generated inputs, rule confirmed against the request")
        }
        return lines.joined(separator: "\n")
    }

    static let fields = ["CAUSE", "LOCATION", "FIX_PLAN", "RECHECK"]

    /// The builder states its understanding before editing, in fields that can be
    /// compared across rounds. The dimension list is generic (inclusion, ordering,
    /// boundaries, invalid input, representation units) — no task-specific hints.
    static func diagnosisAsk(objective: String, feedbackHead: String, previousAttempts: [String], map: String) -> String {
        var ask = objective + "\n" + feedbackHead + "\n\nDo not write code yet. Trace the failing input through "
            + "the current code step by step, checking each dimension: which inputs are included/excluded, "
            + "ordering and tie-breaking, boundaries (just below / at / above, leading/trailing/empty), "
            + "invalid or empty input, and representation units (Character vs unicode scalar vs byte, rounding, sign). "
            + "Then answer with exactly these four lines, one short sentence each:\n"
            + "CAUSE: <the exact mechanism that produces the observed value instead of the expected one>\n"
            + "LOCATION: <file and function/line that must change>\n"
            + "FIX_PLAN: <what will change there, and what deliberately stays unchanged>\n"
            + "RECHECK: <the concrete case you will walk through after the fix, with its expected result>"
        if !previousAttempts.isEmpty {
            ask += "\n\nPrevious repair attempts and why they did not pass:\n"
                + previousAttempts.joined(separator: "\n")
                + "\nYour CAUSE must explain why the previous fix left the observed value wrong, and your "
                + "FIX_PLAN must differ from it in mechanism, not only in wording. Resubmitting the same "
                + "change (modulo comments or whitespace) is rejected without being applied."
        }
        return ask + "\nEDITABLE: " + map
    }

    /// Parses the four fields; continuation lines belong to the field above them.
    static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:], current: String?
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let field = fields.first(where: { line.hasPrefix($0 + ":") }) {
                current = field
                result[field] = String(line.dropFirst(field.count + 1)).trimmingCharacters(in: .whitespaces)
            } else if let current, !line.isEmpty {
                result[current] = ((result[current] ?? "") + " " + line).trimmingCharacters(in: .whitespaces)
            }
        }
        return result.filter { !$0.value.isEmpty }
    }

    static func missingFields(_ parsed: [String: String]) -> [String] {
        fields.filter { parsed[$0] == nil }
    }

    /// True once the answer stopped landing, not just once it misformatted one field. The four
    /// fields are requested in a fixed order; a missing RECHECK (the last one) alongside anything
    /// present before it means generation was cut off before finishing, same as 2+ fields missing
    /// outright — a ">= 2 missing" gate alone let a cut-off answer through whenever the model had
    /// gotten through CAUSE/LOCATION/FIX_PLAN first (s-171 round 2: the answer ran long re-tracing
    /// the arithmetic and was cut off by the output cap before RECHECK ever appeared).
    static func needsRetry(_ parsed: [String: String]) -> Bool {
        missingFields(parsed).count >= 2 || parsed[fields.last!] == nil
    }

    /// False once half or more of the four fields never landed even after the one bounded re-ask —
    /// what is left is whatever text survived a cut-off generation, not a stated diagnosis, and
    /// forwarding it verbatim into the builder prompt is what produced
    /// `builderDeclinedOrUnusable(invalidInstruction)` for s-171 round 2.
    static func isUsable(_ parsed: [String: String]) -> Bool {
        missingFields(parsed).count < 2
    }

    /// One-line-per-round summary handed to the next round and kept in the record,
    /// so round 2 is judged against what round 1 actually did (chappy: record
    /// whether the same fix was repeated, and what the observed value became).
    static func attemptSummary(round: Int, diagnosis: [String: String], files: [String],
                               stillFailing: [String], observedAfter: [String], broken: [String] = []) -> String {
        var parts = ["round \(round): files \(files.joined(separator: ", "))"]
        if let cause = diagnosis["CAUSE"] { parts.append("cause stated: \(cause)") }
        if let plan = diagnosis["FIX_PLAN"] { parts.append("fix planned: \(plan)") }
        parts.append(stillFailing.isEmpty ? "examiner tests passed"
                     : "still failing: \(stillFailing.joined(separator: ", "))")
        if !broken.isEmpty { parts.append("passed before, no longer passing: \(broken.joined(separator: ", "))") }
        if !observedAfter.isEmpty { parts.append("observed after fix: " + observedAfter.joined(separator: "; ")) }
        return "- " + parts.joined(separator: " | ")
    }
}
