import Foundation

/// Generic support for the practical agent loop (2026-12-18): the three
/// failure shapes measured on 2026-12-17/18 were (1) continuation runs
/// re-reading everything they had already settled, burning the
/// observation budget before editing; (2) an edit quietly rewriting
/// existing settings keys / choices / defaults that the task never
/// named, regressing tests the model then could not repair in budget;
/// (3) screen-scale generation inventing types and members that the
/// accepted core never declared, with several broken files landing at
/// once. Everything here is mechanical and task-agnostic: a fixed-shape
/// state summary, test-result parsing for a regression gate, a
/// settings-surface diff, and a declared-type contract check. Diagnosis
/// and repair stay with the model.

// MARK: - Run state summary (continuation handoff)

/// What a previous run settled, in fixed fields, so a continuation run
/// starts from facts instead of re-observing the tree. The harness
/// writes this after every round; a supervisor passes the file to the
/// next run, which pins it into the initial prompt and refuses
/// re-observation of the files it lists (unless the current diagnostics
/// name the file).
public struct PracticalRunStateSummary: Codable, Equatable, Sendable {
    public struct GeneratedFile: Codable, Equatable, Sendable {
        public var path: String
        /// Declaration lines (types, members, functions) as last written.
        public var declarations: [String]
        public init(path: String, declarations: [String]) {
            self.path = path
            self.declarations = declarations
        }
    }

    /// Files generated or confirmed by earlier work, with declarations.
    public var generatedFiles: [GeneratedFile] = []
    /// Acceptance tests known to pass at the last verification.
    public var passingAcceptanceTests: [String] = []
    /// Verification commands (by index) known to pass.
    public var passingVerifyCommands: [Int] = []
    /// Latest known diagnostics (error lines), newest state only.
    public var knownDiagnostics: [String] = []
    /// Reasons earlier edit batches were rejected, deduplicated.
    public var rejectedReasons: [String] = []
    /// What remains, as far as the harness can state mechanically.
    public var remainingTasks: [String] = []
    /// Fact / inference / unconfirmed, kept apart (external review
    /// 2026-12-18): a summary that mixes them becomes a compressed
    /// hallucination the next run treats as ground truth. The
    /// harness fills facts only from things it executed or read
    /// (verification exit codes, test names, applied paths);
    /// model claims are recorded as inferences, never facts;
    /// anything not yet executed or observed is unconfirmed.
    public var facts: [String] = []
    public var inferences: [String] = []
    public var unconfirmed: [String] = []
    public var observations: Int = 0
    public var editRounds: Int = 0
    public var rejectedEdits: Int = 0
    public var gatedObservations: Int = 0

    public init() {}

    public var confirmedPaths: Set<String> { Set(generatedFiles.map(\.path)) }

    public mutating func recordGeneratedFile(path: String, declarations: [String]) {
        generatedFiles.removeAll { $0.path == path }
        generatedFiles.append(GeneratedFile(path: path, declarations: declarations))
        generatedFiles.sort { $0.path < $1.path }
    }

    public mutating func recordDeletedFile(path: String) {
        generatedFiles.removeAll { $0.path == path }
    }

    public mutating func recordRejection(_ reason: String) {
        let trimmed = String(reason.prefix(300))
        if !rejectedReasons.contains(trimmed) {
            rejectedReasons.append(trimmed)
        }
        if rejectedReasons.count > 20 {
            rejectedReasons.removeFirst(rejectedReasons.count - 20)
        }
    }

    /// Fixed-shape rendering for the initial prompt. Capped so the
    /// summary itself cannot crowd out the instruction.
    public func rendered() -> String {
        var lines: [String] = [
            "確定済み事項（前回までの実行で確定した状態。再観測で確かめ直さないこと）:",
        ]
        if generatedFiles.isEmpty {
            lines.append("- 生成済みファイル: なし")
        } else {
            lines.append("- 生成済みファイルと公開宣言:")
            for file in generatedFiles {
                lines.append("  \(file.path):")
                for declaration in file.declarations.prefix(100) {
                    lines.append("    \(declaration)")
                }
            }
        }
        lines.append(
            "- 合格済み受け入れテスト: "
                + (passingAcceptanceTests.isEmpty
                    ? "なし" : passingAcceptanceTests.joined(separator: ", ")))
        lines.append(
            "- 合格済み検証コマンド番号: "
                + (passingVerifyCommands.isEmpty
                    ? "なし" : passingVerifyCommands.map(String.init).joined(separator: ", ")))
        lines.append("- 既知の診断:")
        if knownDiagnostics.isEmpty {
            lines.append("  なし")
        } else {
            for diagnostic in knownDiagnostics.prefix(20) {
                lines.append("  \(diagnostic)")
            }
        }
        lines.append("- 過去の却下理由（同じ編集を繰り返さないこと）:")
        if rejectedReasons.isEmpty {
            lines.append("  なし")
        } else {
            for reason in rejectedReasons {
                lines.append("  \(reason)")
            }
        }
        lines.append(
            "- 残タスク: "
                + (remainingTasks.isEmpty ? "不明（依頼と診断から判断すること）"
                    : remainingTasks.joined(separator: " / ")))
        lines.append("- 事実（ハーネスが実行・観測で確認したもの）:")
        lines.append(contentsOf: facts.isEmpty
            ? ["  なし"] : facts.suffix(12).map { "  \($0)" })
        lines.append("- 推測（モデルの申告。事実として扱わないこと）:")
        lines.append(contentsOf: inferences.isEmpty
            ? ["  なし"] : inferences.suffix(6).map { "  \($0)" })
        lines.append("- 未確認（まだ実行・観測していないもの）:")
        lines.append(contentsOf: unconfirmed.isEmpty
            ? ["  なし"] : unconfirmed.suffix(12).map { "  \($0)" })
        lines.append(
            "- 前回までの消費: 観測\(observations)回・編集\(editRounds)往復"
                + "・却下\(rejectedEdits)回")
        var text = lines.joined(separator: "\n")
        if text.count > 14_000 {
            text = String(text.prefix(14_000)) + "\n…（状態要約は上限のためここまで）"
        }
        return text
    }
}

/// Declaration lines of one source file (types, members, functions,
/// cases), mechanically extracted for the state summary and the type
/// contract. Bodies are not included; the point is the API surface.
public enum PracticalDeclarationIndex {
    public static func declarations(in source: String, limit: Int = 160) -> [String] {
        let markers = [
            "struct ", "class ", "enum ", "protocol ", "extension ",
            "actor ", "func ", "init(", "init?", "typealias ",
            "var ", "let ", "case ",
        ]
        var lines: [String] = []
        for rawLine in source.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            var stripped = line
            for prefix in [
                "public ", "private ", "fileprivate ", "internal ",
                "final ", "static ", "class ", "@Observable ",
                "override ", "mutating ", "nonisolated ",
            ] where stripped.hasPrefix(prefix) {
                stripped = String(stripped.dropFirst(prefix.count))
            }
            // `class func` / `class var` lose their marker above; the
            // remaining `func`/`var` still matches.
            guard markers.contains(where: { stripped.hasPrefix($0) }) else { continue }
            // Skip local-looking assignments inside bodies: a member
            // declaration has a type annotation or is a computed
            // property; a plain `let x = ...` at any indent is kept
            // only when it looks like a stored constant of a type
            // (heuristic: no function call on the right side is too
            // strict for defaults, so keep it — the cap bounds noise).
            let cleaned = line.hasSuffix("{")
                ? String(line.dropLast()).trimmingCharacters(in: .whitespaces)
                : line
            lines.append(String(cleaned.prefix(160)))
            if lines.count >= limit { break }
        }
        return lines
    }

    /// Whether the capped declaration list actually describes the
    /// whole file. A several-thousand-line file's first capped
    /// declarations settle nothing: gating its re-observation would
    /// block the model from finding edit anchors it cannot see in
    /// the summary, so such files are never treated as settled.
    public static func fullyDescribes(source: String) -> Bool {
        declarations(in: source, limit: 161).count <= 160
    }

    public static func declaredTypeNames(in source: String) -> Set<String> {
        var names: Set<String> = []
        let pattern = #"(?:struct|class|enum|protocol|actor|typealias)\s+([A-Z][A-Za-z0-9_]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return names }
        let range = NSRange(source.startIndex..., in: source)
        for match in regex.matches(in: source, range: range) {
            if let nameRange = Range(match.range(at: 1), in: source) {
                names.insert(String(source[nameRange]))
            }
        }
        return names
    }
}

// MARK: - Test-result parsing (regression gate)

/// Passing / failing test names from verification output, across the
/// three shapes the harness actually sees: XCTest, Swift Testing, and
/// plain `PASS name` / `FAIL name` lines from supervisor scripts.
public enum PracticalTestResults {
    public struct Outcome: Equatable, Sendable {
        public var passing: Set<String> = []
        public var failing: Set<String> = []
        public init() {}
    }

    public static func parse(_ output: String) -> Outcome {
        var outcome = Outcome()
        for rawLine in output.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            // XCTest: Test Case '-[Suite testName]' passed (0.001 seconds).
            //         Test Case 'Suite.testName' failed (0.001 seconds).
            if line.hasPrefix("Test Case '"),
               let close = line.range(of: "' ") {
                var name = String(line[line.index(line.startIndex, offsetBy: 11)..<close.lowerBound])
                name = name.trimmingCharacters(in: CharacterSet(charactersIn: "-[]"))
                    .replacingOccurrences(of: " ", with: ".")
                if line.contains("' passed") {
                    outcome.passing.insert(name)
                    outcome.failing.remove(name)
                } else if line.contains("' failed") {
                    outcome.failing.insert(name)
                    outcome.passing.remove(name)
                }
                continue
            }
            // Swift Testing: ✔ Test name() passed after 0.001 seconds.
            //                ✘ Test name() recorded an issue at ...
            if line.hasPrefix("✔ Test ") || line.hasPrefix("✘ Test ") {
                let rest = String(line.dropFirst(7))
                if let paren = rest.range(of: "(") {
                    let name = String(rest[..<paren.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                    if line.hasPrefix("✔") {
                        outcome.passing.insert(name)
                        outcome.failing.remove(name)
                    } else {
                        outcome.failing.insert(name)
                        outcome.passing.remove(name)
                    }
                }
                continue
            }
            // Supervisor scripts: PASS name / FAIL name (optionally
            // "PASS: name"). The name is the rest of the line.
            for (prefix, isPass) in [("PASS", true), ("FAIL", false)] {
                guard line.hasPrefix(prefix) else { continue }
                let rest = line.dropFirst(prefix.count)
                guard let first = rest.first, first == " " || first == ":" else { continue }
                let name = rest.trimmingCharacters(
                    in: CharacterSet(charactersIn: " :"))
                guard !name.isEmpty, name.count <= 120 else { continue }
                if isPass {
                    outcome.passing.insert(name)
                    outcome.failing.remove(name)
                } else {
                    outcome.failing.insert(name)
                    outcome.passing.remove(name)
                }
            }
        }
        return outcome
    }

    /// Tests that passed before the edits and fail now. A test that was
    /// already failing (or did not exist) at baseline is not a
    /// regression the edit introduced.
    public static func newFailures(
        baseline: Outcome, current: Outcome
    ) -> [String] {
        current.failing.intersection(baseline.passing).sorted()
    }
}
