import Foundation

enum StructuredModelResponse {
    static func jsonText(from response: String) -> String {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        var lines = trimmed.components(separatedBy: .newlines)
        guard lines.count >= 2 else { return trimmed }
        lines.removeFirst()
        if lines.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether `text` looks cut off before its JSON closed — unbalanced `{}`/`[]` or an unterminated string, both
    /// outside string literals so braces inside quoted text are not miscounted. A response that ends this way was
    /// very likely interrupted (a stream or model stop, not a wrong answer on its own terms) rather than simply
    /// wrong (2026-12-26, Eden B-3: a plan cut off mid-stream read as 「安全なJSONとして読み取れませんでした」, which
    /// never said the model itself had stopped).
    static func looksTruncated(_ text: String) -> Bool {
        var depth = 0
        var insideString = false
        var escaped = false
        for character in text {
            if insideString {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { insideString = false }
                continue
            }
            switch character {
            case "\"": insideString = true
            case "{", "[": depth += 1
            case "}", "]": depth -= 1
            default: break
            }
        }
        return insideString || depth > 0
    }
}
