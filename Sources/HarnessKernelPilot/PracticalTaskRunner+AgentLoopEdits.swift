import Foundation
import HarnessCore
import HarnessExecution

extension AgentLoop {
    // MARK: - Edits

    /// Validates the whole batch against the current files first, then
    /// writes. A rejected batch changes nothing.
    // Widened from private: called from run() in PracticalTaskRunner+AgentLoop.swift, nothing outside the module could reach either either way.
    func applyEdits(_ edits: [EditItem], round: Int) throws -> [String] {
        guard edits.count <= 6 else {
            throw PracticalTaskRunner.Failure.agent(
                "1回の編集は6ファイルまで。分けて提出すること")
        }
        // One response has a hard output ceiling; a batch that tries to
        // write a whole app at once arrives truncated and applies
        // nothing. Bound the batch so splitting is the only way through.
        let batchCharacters = edits.reduce(0) {
            $0 + ($1.content?.count ?? 0) + ($1.find?.count ?? 0)
                + ($1.replace?.count ?? 0)
        }
        guard batchCharacters <= 24_000 else {
            throw PracticalTaskRunner.Failure.agent(
                "1回の編集は合計24,000文字まで（今回は\(batchCharacters)文字）。"
                + "中核から順に分けて提出すること")
        }
        // `after == nil` is a deletion, under exactly the same policy
        // (prefix / extension / protected / jail) as a write: removing an
        // obsolete file is part of real multi-file work, and without it
        // the model can only leave dead code behind.
        var planned: [(path: String, before: String?, after: String?)] = []
        var seen: Set<String> = []
        for edit in edits {
            let path = edit.path.trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(".."),
                  !seen.contains(path) else {
                throw PracticalTaskRunner.Failure.agent("不正な編集パス: \(edit.path)")
            }
            seen.insert(path)
            if let violation = policy.violation(for: path) {
                throw PracticalTaskRunner.Failure.agent(violation)
            }
            let url = root.appendingPathComponent(path)
            let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
            guard resolved.path.hasPrefix(root.path + "/") else {
                throw PracticalTaskRunner.Failure.agent("作業ルートの外への編集: \(path)")
            }
            let before = try? String(contentsOf: url, encoding: .utf8)
            let after: String?
            switch (edit.content, edit.find, edit.replace, edit.delete ?? false) {
            case (.none, .none, .none, true):
                guard before != nil else {
                    throw PracticalTaskRunner.Failure.agent(
                        "\(path): 存在しないファイルは削除できない")
                }
                after = nil
            case let (.some(content), .none, .none, false):
                guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      content.utf8.count <= 80_000 else {
                    throw PracticalTaskRunner.Failure.agent("\(path): content が空か大きすぎる")
                }
                guard content != before else {
                    throw PracticalTaskRunner.Failure.agent(
                        "\(path): content が現在の内容と同じで何も変わらない")
                }
                after = content
            case let (.none, .some(find), .some(replace), false):
                guard let before else {
                    throw PracticalTaskRunner.Failure.agent("\(path): 存在しないファイルへの find/replace")
                }
                guard !find.isEmpty else {
                    throw PracticalTaskRunner.Failure.agent("\(path): find が空")
                }
                guard find != replace else {
                    throw PracticalTaskRunner.Failure.agent(
                        "\(path): find と replace が同じで何も変わらない。"
                        + "実際に変える内容を提出すること")
                }
                let occurrences = before.components(separatedBy: find).count - 1
                guard occurrences == 1 else {
                    throw PracticalTaskRunner.Failure.agent(
                        "\(path): "
                        + PracticalAnchorDiagnostics.diagnose(
                            content: before, find: find))
                }
                after = before.replacingOccurrences(of: find, with: replace)
            default:
                throw PracticalTaskRunner.Failure.agent(
                    "\(path): content か find+replace か delete のどれか1つだけを指定すること")
            }
            planned.append((path, before, after))
        }

        // Deterministic gates, checked against the planned batch
        // before anything is written. None of these judge the task;
        // they protect settled behaviour and the frozen contract.
        if stagedAfterFreeze, contractTypes != nil, planned.count > 1 {
            throw PracticalTaskRunner.Failure.agent(
                "型契約の凍結後は1ファイルずつ提出し、ビルド確認を通してから次へ進むこと"
                + "（今回は\(planned.count)ファイル）")
        }
        for item in planned {
            if let before = item.before, let after = item.after {
                let violations = PracticalSettingsSurface.violations(
                    before: before, after: after,
                    instruction: instruction, path: item.path)
                if !violations.isEmpty {
                    throw PracticalTaskRunner.Failure.agent(
                        violations.joined(separator: "\n"))
                }
            }
            if let contractTypes, let after = item.after,
               item.path.hasSuffix(".swift") {
                let unknown = PracticalTypeContract.unknownTypes(
                    in: after, declared: contractTypes)
                if !unknown.isEmpty {
                    throw PracticalTaskRunner.Failure.agent(
                        "\(item.path): 宣言一覧（型契約）に無い型を使っている: "
                            + unknown.joined(separator: ", ")
                            + "。確定済み事項の宣言にある型を使うか、"
                            + "その型をこのファイルで定義すること")
                }
            }
        }

        let recordDir = evidence.appendingPathComponent("edits-round-\(round)")
        try FileManager.default.createDirectory(at: recordDir, withIntermediateDirectories: true)
        for (index, item) in planned.enumerated() {
            let stem = String(format: "%02d-%@", index + 1,
                              item.path.replacingOccurrences(of: "/", with: "_"))
            try (item.before ?? "(new file)\n").write(
                to: recordDir.appendingPathComponent(stem + ".before"),
                atomically: true, encoding: .utf8)
            try (item.after ?? "(deleted)\n").write(
                to: recordDir.appendingPathComponent(stem + ".after"),
                atomically: true, encoding: .utf8)
            let url = root.appendingPathComponent(item.path)
            if let after = item.after {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try after.write(to: url, atomically: true, encoding: .utf8)
            } else {
                try FileManager.default.removeItem(at: url)
            }
        }
        if contractTypes != nil {
            for item in planned {
                if let after = item.after {
                    contractTypes?.formUnion(
                        PracticalDeclarationIndex.declaredTypeNames(in: after))
                }
            }
        }
        return planned.map(\.path)
    }
}
