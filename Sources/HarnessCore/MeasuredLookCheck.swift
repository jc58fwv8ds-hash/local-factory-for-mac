import Foundation

/// What a screen still has of its old look although the measured rules of a picture were to take its place (2026-12-24: the step
/// said 「.bold() は外す」, the writer left it in beside the new card, and the model that checks a step answered OK).
public enum MeasuredLookCheck {
    public static let opening = "参考から測った見た目にまだ合わせていない所があります"

    /// For the writer, line by line; nil when nothing is left or the request brought no `Look.swift`.
    public static func left(request: String, path: String, text: String) -> String? {
        let left = rests(request: request, path: path, text: text)
        guard !left.isEmpty else { return nil }
        return opening + ": " + left.prefix(8).joined(separator: "、") + "。そこを Look の値に合わせ、ほかは変えないでください。"
    }

    private static func rests(request: String, path: String, text: String) -> [String] {
        guard request.contains(DesignTaste.lookFileMark), path.hasSuffix(".swift"), !path.contains("Tests/"),
              !isLookFile(path), text.contains("import SwiftUI") else { return [] }
        let code = text.components(separatedBy: "\n#Preview")[0].components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"(^|\s)//.*$"#, with: "", options: .regularExpression) }
        var left = rules(request).flatMap { rule in
            places(of: rule.pattern, in: code, exceptPictures: rule.isForWords).map { "「\($0)」(\(rule.todo))" }
        }
        if code.contains(where: { $0.contains(".navigationTitle(") }), !code.contains(where: { $0.contains(".lookScreen()") }) {
            left.append(".navigationTitle が付いている部品に .lookScreen() がない")
        }
        return left
    }

    /// The plan with the app's screens it leaves out although they still have their old look (2026-12-24: the planner sees only
    /// the names of the files; the list's own screen was not in its plan, and kept its grey ground and its bold title).
    public static func completed(_ plan: ArtifactCreationPlan, rootURL: URL) -> ArtifactCreationPlan {
        guard let look = plan.targets.map(\.relativePath).first(where: isLookFile) else { return plan }
        let old = screens(besides: look, request: plan.instruction, rootURL: rootURL).compactMap { file -> ArtifactCreationTarget? in
            let left = rests(request: plan.instruction, path: file.path, text: file.text)
            return left.isEmpty ? nil : ArtifactCreationTarget(relativePath: file.path, instruction:
                "この画面のファイルを「使い方」のとおりに変える。前の見た目が残っている所: " + left.prefix(8).joined(separator: "、"))
        }
        // Of a file named twice, a plan keeps the first step.
        return ArtifactCreationPlan(id: plan.id, instruction: plan.instruction, targets: plan.targets + old)
    }

    /// The same, at the end, over all a run saved and the app's other screens.
    public static func diagnostics(request: String?, rootURL: URL, savedFiles: [String]) -> [BuildFailureDiagnostic] {
        guard let request else { return [] }
        let others = savedFiles.first(where: isLookFile).map { screens(besides: $0, request: request, rootURL: rootURL).map(\.path) } ?? []
        return Set(savedFiles + others).sorted().compactMap { path in
            guard let text = try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8),
                  let left = left(request: request, path: path, text: text) else { return nil }
            return BuildFailureDiagnostic(validationKind: .build, relativePath: path, line: nil, column: nil, message: left)
        }
    }

    private static func isLookFile(_ path: String) -> Bool { (path as NSString).lastPathComponent == "Look.swift" }

    /// The files with screens in the folder of the app the look file belongs to: a widget beside it cannot use its names. None
    /// when the person asked for one part of the app.
    private static func screens(besides look: String, request: String, rootURL: URL) -> [(path: String, text: String)] {
        guard request.contains(DesignTaste.lookFileMark), !isForOnePart(request) else { return [] }
        func folder(_ path: String) -> String { path.contains("/") ? String(path.prefix { $0 != "/" }) : "" }
        return SwiftOutline.iPhoneFiles(under: rootURL).filter { folder($0.path) == folder(look) && !SwiftOutline(path: $0.path, text: $0.text).views.isEmpty }
    }

    /// 「設定画面をこの雰囲気に」, 「一覧だけ」, in the person's own words, which stand before the rules.
    static func isForOnePart(_ request: String) -> Bool {
        request.components(separatedBy: DesignTaste.rulesMark)[0].range(
            of: #"(?<=[\p{Han}\p{Katakana}ー])(?<!全|各|毎|アプリ)画面(を|に|へ|は)|(画面|一覧|シート|タブ|カード|ボタン)(だけ|のみ)"#, options: .regularExpression) != nil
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
