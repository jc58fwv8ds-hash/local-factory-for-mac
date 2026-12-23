import Foundation

/// What a screen still has of its old look although the measured rules of a picture were to take its place (2026-12-24: the step
/// said 「.bold() は外す」, the writer left it in beside the new card, and the model that checks a step answered OK).
public enum MeasuredLookCheck {
    public static let opening = "参考から測った見た目にまだ合わせていない所があります"

    /// For the writer, line by line; nil when nothing is left or the request brought no `Look.swift`.
    public static func left(request: String, path: String, text: String) -> String? {
        guard request.contains(DesignTaste.lookFileMark), path.hasSuffix(".swift"), !path.contains("Tests/"),
              (path as NSString).lastPathComponent != "Look.swift", text.contains("import SwiftUI") else { return nil }
        let code = text.components(separatedBy: "\n#Preview")[0].components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"(^|\s)//.*$"#, with: "", options: .regularExpression) }
        var left = rules(request).flatMap { rule in
            places(of: rule.pattern, in: code, exceptPictures: rule.isForWords).map { "「\($0)」(\(rule.todo))" }
        }
        if code.contains(where: { $0.contains(".navigationTitle(") }), !code.contains(where: { $0.contains(".lookScreen()") }) {
            left.append(".navigationTitle が付いている部品に .lookScreen() がない")
        }
        guard !left.isEmpty else { return nil }
        return opening + ": " + left.prefix(8).joined(separator: "、") + "。そこを Look の値に合わせ、ほかは変えないでください。"
    }

    /// The same, at the end, over all a run saved.
    public static func diagnostics(request: String?, rootURL: URL, savedFiles: [String]) -> [BuildFailureDiagnostic] {
        guard let request else { return [] }
        return Set(savedFiles).sorted().compactMap { path in
            guard let text = try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8),
                  let left = left(request: request, path: path, text: text) else { return nil }
            return BuildFailureDiagnostic(validationKind: .build, relativePath: path, line: nil, column: nil, message: left)
        }
    }

    /// `isForWords`: a symbol may keep its size and colour.
    private static func rules(_ request: String) -> [(pattern: String, todo: String, isForWords: Bool)] {
        let thick = #"\.(semibold|bold|heavy|black)\b"#
        return [
            request.contains(DesignTaste.noBold) ? (#"\.bold\(|\.(fontWeight|weight)\([^)]*"# + thick + #"|\bweight:\s*"# + thick, "太字を外す", false) : nil,
            (#"\.font\((?![^)]*\bLook\.)"#, "Look.heading、Look.bodyText、Look.small のどれかにする", true),
            (#"\.borderedProminent\b"#, ".lookButton() にする", false),
            request.contains("影なし") ? (#"\.shadow\("#, "影を外す", false) : nil,
            (#"\.foreground(Style|Color)\([^)]*\.(green|blue|orange|yellow|purple|pink|mint|teal|cyan|indigo|brown|accentColor)\b"#, "色を外す", true),
        ].compactMap { $0 }
    }

    /// The lines the pattern is on, each once.
    private static func places(of pattern: String, in code: [String], exceptPictures: Bool) -> [String] {
        code.indices.filter { index in
            code[index].range(of: pattern, options: .regularExpression) != nil && !(exceptPictures && isOnPicture(index, code))
        }.map { String(code[$0].trimmingCharacters(in: .whitespaces).prefix(80)) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Whether the modifier on this line belongs to an `Image`, on the same line or on the one its chain begins on.
    private static func isOnPicture(_ index: Int, _ code: [String]) -> Bool {
        let start = code[...index].lastIndex { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(".") } ?? index
        return code[start].contains("Image(") && !code[start].contains("Text(")
    }
}
