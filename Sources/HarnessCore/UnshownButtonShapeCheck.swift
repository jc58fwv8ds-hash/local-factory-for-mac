import Foundation

/// A new button shape that no iPhone ever shows: the system's bordered styles draw their own capsule, and cutting it with
/// `.clipShape` or `.cornerRadius` only cuts where nothing is. `.buttonBorderShape` is what the styles listen to.
/// 2026-12-23: 「ここのボタンの形を丸から四角にして」 got `.clipShape(RoundedRectangle(cornerRadius: 10))` behind `.buttonStyle(.borderedProminent)`,
/// built, passed its tests, was reported as 「できました」, and not one pixel had changed. Measured on iOS 27 with 29 forms of the code.
/// Not seen here: a style that comes from around the button (`VStack { Button … }.buttonStyle(…)`).
public enum UnshownButtonShapeCheck {
    /// Only what this run wrote: where a cut was without effect before, the person has the capsule and did not ask about it.
    public static func diagnostics(rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        let saved = SwiftOutline.iPhoneFiles(under: rootURL).filter { savedFiles.contains($0.path) }
        return saved.flatMap { file -> [Finding] in
            let found = findings(in: file.path, file.text)
            guard !found.isEmpty, found.count > (before(file.path).map { findings(in: file.path, $0).count } ?? 0) else { return [] }
            return found
        }.map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int
        /// As written: `.clipShape`.
        let cut: String

        var message: String {
            "ボタンの形を変える `\(cut)` が、画面では何も変えません。`.buttonStyle(.borderedProminent)` などのシステムの形は自分で両端の丸い形を描くので、"
                + "`\(cut)` で切っても丸いままです。ビルドもテストも通りますが、頼まれた形になっていません。"
                + "このボタンの `\(cut)(…)` を外し、代わりに `.buttonBorderShape(.roundedRectangle(radius: …))` を付けてください。"
                + "角の半径は今書いてある値を使い、角を丸めない形なら 0 にしてください。ほかの所は変えないでください。"
        }
    }

    static func findings(in path: String, _ text: String) -> [Finding] {
        let source = SwiftOutline(path: path, text: text)
        return source.buttons(in: 0..<source.count).compactMap { button in
            let modifiers = source.modifiers(after: button.upperBound)
            func first(_ pattern: String) -> Int? { modifiers.firstIndex { source.matches("^\\.(\(pattern))", in: $0) } }
            let shape = #"\(\s*(RoundedRectangle|UnevenRoundedRectangle|Rectangle|ContainerRelativeShape|\.rect)\b"#
            guard first(#"buttonStyle\s*\(\s*(\.(bordered|borderedProminent|glass|glassProminent)|(Bordered|BorderedProminent|Glass|GlassProminent)ButtonStyle)\b"#) != nil,
                  first(#"buttonBorderShape\s*\(\s*(\.|ButtonBorderShape\.)roundedRectangle"#) == nil,
                  let cut = first(#"cornerRadius\s*\(|(clipShape|mask)\s*"# + shape) else { return nil }
            // Cut together with something drawn around the button, or with a size of its own, it does show.
            if let drawn = first(#"(background|overlay|border|frame|glassEffect)\b"#), drawn < cut { return nil }
            return Finding(path: path, line: source.line(of: modifiers[cut].lowerBound), cut: source.name(of: modifiers[cut]))
        }
    }
}
