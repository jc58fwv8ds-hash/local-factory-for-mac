import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

extension AgentLoop {
    /// A deterministic index of the declarations already in the tree
    /// (types and function signatures, per file), pinned into the
    /// initial prompt. Without it the model spends its observation
    /// budget re-reading whole files to learn the API surface, loses
    /// that surface again to context compaction, and invents parallel
    /// types for roles that already exist. Extraction is mechanical —
    /// no model call, no task-specific knowledge — and capped so a
    /// large tree cannot crowd out the instruction.
    // Widened from private: called from run() in PracticalTaskRunner+AgentLoop.swift, nothing outside the module could reach either either way.
    func declarationIndex() -> String {
        let fm = FileManager.default
        guard let walker = fm.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return "（なし）" }
        let markers = [
            "struct ", "class ", "enum ", "protocol ", "extension ",
            "actor ", "func ", "init(", "typealias ",
        ]
        var sections: [String] = []
        var total = 0
        var paths: [String] = []
        for case let url as URL in walker {
            let relative = String(url.path.dropFirst(root.path.count + 1))
            if relative.contains("/.build/") || relative.hasPrefix(".build/")
                || relative.contains("DerivedData") { continue }
            guard url.pathExtension == "swift" else { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= 300_000 else { continue }
            paths.append(relative)
        }
        for relative in paths.sorted() {
            guard total < 4_500 else {
                sections.append("…（宣言一覧は上限のためここまで）")
                break
            }
            guard let text = try? String(
                contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
            else { continue }
            var lines: [String] = []
            for rawLine in text.components(separatedBy: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                let stripped = line
                    .replacingOccurrences(of: "public ", with: "")
                    .replacingOccurrences(of: "private ", with: "")
                    .replacingOccurrences(of: "final ", with: "")
                    .replacingOccurrences(of: "static ", with: "")
                    .replacingOccurrences(of: "@Observable ", with: "")
                guard markers.contains(where: { stripped.hasPrefix($0) })
                else { continue }
                let cleaned = line.hasSuffix("{")
                    ? String(line.dropLast()).trimmingCharacters(in: .whitespaces)
                    : line
                lines.append(cleaned)
                if lines.count >= 40 { break }
            }
            guard !lines.isEmpty else { continue }
            let section = "\(relative):\n" + lines.map { "  \($0)" }.joined(separator: "\n")
            sections.append(section)
            total += section.utf8.count
        }
        return sections.isEmpty ? "（なし）" : sections.joined(separator: "\n")
    }

    // Widened from private: called from run() too, nothing outside the module could reach either either way.
    func collect() async throws -> String {
        modelCalls += 1
        let request = InferenceRequest(
            runtime: .ollama, modelIdentifier: model, messages: messages,
            maximumOutputTokens: Self.outputTokens, temperature: 0)
        let started = Date()
        let raw = try await DogfoodLocalProposalRunner.collect(request)
        let seconds = Date().timeIntervalSince(started)
        let name = String(format: "model-call-%02d.txt", modelCalls)
        try? raw.write(
            to: evidence.appendingPathComponent(name), atomically: true, encoding: .utf8)
        appendEvidence(
            "model-calls.log",
            "[\(modelCalls)] \(String(format: "%.1f", seconds))s responseBytes=\(raw.utf8.count)\n")
        print("… model call \(modelCalls) (\(String(format: "%.1f", seconds))s)")
        return raw
    }

    /// Old observation bodies are the bulk of the prompt; once the total
    /// grows past the budget, shorten the oldest ones first and say so in
    /// place. The model can always observe again. The budget is in bytes
    /// against the model route's scope guard (promptBytes/2 + output
    /// tokens <= 32,768), with headroom: 50,000/2 + 6,144 = 31,144.
    ///
    /// Edit submissions are the other bulk, and the one that grows with
    /// task size: a multi-file app is several large JSON bodies, and
    /// keeping every one verbatim crowds out the room needed to write
    /// the next file. Past submissions are stubbed the same way (the
    /// applied paths stay in the verification message, and current file
    /// contents are always re-observable), as are old verification
    /// reports. The most recent few of each stay intact so repair work
    /// keeps its immediate context.
    // Widened from private: called from run() too, nothing outside the module could reach either either way.
    func compactMessages(budget: Int = 50_000) {
        var total = messages.reduce(0) { $0 + $1.content.utf8.count }
        guard total > budget else { return }
        func replace(_ index: Int, with shortened: String) {
            total -= messages[index].content.utf8.count - shortened.utf8.count
            messages[index] = InferenceMessage(
                role: messages[index].role, content: shortened)
        }
        // First pass: shorten old observation bodies.
        for index in messages.indices where total > budget {
            let message = messages[index]
            guard message.role == .user,
                  message.content.hasPrefix("観測結果"),
                  message.content.utf8.count > 900 else { continue }
            replace(index, with: String(message.content.prefix(300))
                + "\n…（古い観測結果は文脈節約のため省略した。必要なら再観測すること）")
        }
        // Second pass: stub the oldest observation results entirely,
        // keeping the most recent few intact.
        let observationIndices = messages.indices.filter {
            messages[$0].role == .user && messages[$0].content.hasPrefix("観測結果")
        }
        for index in observationIndices.dropLast(2) where total > budget {
            replace(index, with: "観測結果（文脈節約のため省略。必要なら再観測すること）")
        }
        // Third pass: stub past edit submissions. Even the latest one is
        // expendable once applied: the paths stay in the verification
        // message and the current contents are re-observable, while a
        // verbatim mega-edit is what overflows the prompt.
        let editIndices = messages.indices.filter {
            messages[$0].role == .assistant
                && messages[$0].content.contains("\"edits\"")
                && messages[$0].content.utf8.count > 900
        }
        for index in editIndices where total > budget {
            replace(index, with:
                "{\"action\":\"edit\",\"edits\":[]}"
                + "（過去の編集提出は文脈節約のため省略した。適用済みパスは検証結果に残っている。"
                + "現在の内容は観測で確認すること）")
        }
        // Fourth pass: shorten old verification reports, keeping the
        // latest one (the diagnostics being repaired right now).
        let verifyIndices = messages.indices.filter {
            messages[$0].role == .user
                && messages[$0].content.hasPrefix("編集を適用した")
                && messages[$0].content.utf8.count > 1_200
        }
        for index in verifyIndices.dropLast(1) where total > budget {
            let head = messages[index].content
                .components(separatedBy: "\n").prefix(3).joined(separator: "\n")
            replace(index, with: head
                + "\n…（古い検証報告は文脈節約のため省略した）")
        }
        // Last resort: stub every remaining large observation and edit
        // submission. The instruction, context and latest verification
        // report are what must survive.
        if total > budget {
            for index in observationIndices where total > budget {
                replace(index, with: "観測結果（文脈節約のため省略。必要なら再観測すること）")
            }
            for index in editIndices where total > budget {
                replace(index, with:
                    "{\"action\":\"edit\",\"edits\":[]}"
                    + "（過去の編集提出は文脈節約のため省略した）")
            }
        }
        // Final pass: many small messages (short edits, short reports)
        // can still sum past the budget, and none of the passes above
        // touches them. Stub the oldest history outright, keeping the
        // system prompt, the initial instruction and the most recent
        // few messages. Current file contents are re-observable.
        if total > budget, messages.count > 8 {
            for index in 2..<(messages.count - 6) where total > budget {
                guard messages[index].content.utf8.count > 200 else { continue }
                replace(index, with: "（古い履歴は文脈節約のため省略した）")
            }
        }
    }
}
