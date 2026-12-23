import Foundation
import HarnessCore

/// A picture given as a model for the look (2026-12-23: described in words by the model that sees pictures, a web page's look
/// reached the plan as 「薄いグレー（またはオフホワイト）」 and a list of what was written on the page; every value in the code was made up).
extension WorkspaceStore {
    /// The rules measured in the pictures, as the text that goes with the request; nil when none is asked for or can be measured.
    func tasteRequest(_ text: String, images: [InferenceImage], root: String, projectID id: UUID) async -> String? {
        guard !images.isEmpty, DesignTaste.isAsked(text) else { return nil }
        let pictures = images.map { (data: $0.data, lines: $0.recognizedText?.lines ?? []) }
        let measured = await Task.detached(priority: .userInitiated) {
            DesignTaste.measure(pictures).map { (rules: $0.rules, request: $0.request(projectAt: URL(fileURLWithPath: root))) }
        }.value
        guard let measured else { return nil }
        note("参考の画像から、次の規則を測りました。この値だけを使い、画像にある文章やロゴは使いません。\n"
            + measured.rules.map { "・" + $0 }.joined(separator: "\n"), to: id)
        return (Self.asksOnlyForLook(text) ? LookOnlyCheck.mark + "\n\n" : "") + measured.request
    }

    nonisolated static func asksOnlyForLook(_ text: String) -> Bool {
        text.range(of: "追加|足して|(付|つ)けて|作って|できるように|直して", options: .regularExpression) == nil
    }
}
