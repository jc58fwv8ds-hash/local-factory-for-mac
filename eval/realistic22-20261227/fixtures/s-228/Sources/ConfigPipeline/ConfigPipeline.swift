/// Parses simple `key=value` config text. One entry per line; blank lines and lines without an
/// `=` are skipped (not an error). `validate`/`merge` do not exist yet.
public enum ConfigPipeline {
    /// BUG: does not trim surrounding whitespace from either the key or the value, so
    /// "name = bob" parses to key "name " (with a trailing space), not "name".
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[line.startIndex..<eq])
            let value = String(line[line.index(after: eq)...])
            guard !key.isEmpty else { continue }
            result[key] = value
        }
        return result
    }
}
