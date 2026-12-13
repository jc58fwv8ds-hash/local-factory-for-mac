import Foundation

/// Where a type an error says does not exist is actually declared, or the closest real names
/// (2026-12-13: repairs invented `ApprovalRequest` in HarnessCore six times; the model had no way
/// to look the name up. Prior art: Aider's repo map / Claude Code's grep — retrieval for the model,
/// not a deterministic fix).
public enum ProjectTypeLookup {
    public static func hint(for message: String, projectRoot: URL) -> String? {
        let patterns = [#"no type named '([A-Z][A-Za-z0-9_]*)'"#,
                        #"cannot find type '([A-Z][A-Za-z0-9_]*)'"#,
                        #"'([A-Z][A-Za-z0-9_]*)' is not a member type"#,
                        #"cannot find '([A-Z][A-Za-z0-9_]*)' in scope"#,
                        #"does not conform to protocol '([A-Z][A-Za-z0-9_]*)'"#]
        guard let type = patterns.compactMap({ pattern -> String? in
            message.range(of: pattern, options: .regularExpression)
                .map { String(message[$0].split(separator: "'")[1]) }
        }).first else { return nil }
        var declared: [String] = []
        var similar: [String] = []
        for url in ProjectCallLookup.swiftFiles(in: projectRoot) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard let match = t.range(
                    of: #"(?:struct|class|enum|protocol|typealias|actor)\s+([A-Z][A-Za-z0-9_]*)"#,
                    options: .regularExpression) else { continue }
                let name = String(t[match].split(separator: " ").last ?? "")
                if name == type {
                    declared.append("\(url.lastPathComponent): \(t.prefix(120))")
                    if t.contains("protocol") {
                        let body = text.components(separatedBy: "\n")
                        if let start = body.firstIndex(where: { $0.contains(t) }) {
                            for extra in body.dropFirst(start + 1).prefix(12) {
                                let e = extra.trimmingCharacters(in: .whitespaces)
                                if e == "}" { break }
                                if !e.isEmpty { declared.append("  \(e.prefix(140))") }
                            }
                        }
                    }
                } else if name.contains(type) || type.contains(name) {
                    similar.append(name)
                }
            }
        }
        if !declared.isEmpty {
            return "\(type) は次の所で宣言されています(importや修飾をこれに合わせ、別の場所に作らないこと):\n"
                + declared.prefix(16).map { "- " + $0 }.joined(separator: "\n")
        }
        let names = Array(NSOrderedSet(array: similar)).compactMap { $0 as? String }.prefix(8)
        return "\(type) という型はこのプロジェクトにありません。"
            + (names.isEmpty ? "実在する型に置き換えるか、このファイルの中で定義してください。"
                             : "近い名前: \(names.joined(separator: "、"))。このどれかを使うか、このファイルの中で定義してください。")
    }
}
