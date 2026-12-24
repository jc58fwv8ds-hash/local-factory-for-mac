import Foundation

/// Something a person could do in the app before the run and can do nowhere in it any more, although nobody asked to take it
/// away (2026-12-24: 「いい感じに直して」 wrote seven files anew; deleting by swipe and its question were gone, it built, the tests
/// passed, and 「できました」 said nothing of it). Counted over the whole app: what only moved to another file is not lost.
/// Never one repair by itself: of 14 recorded repairs that took something out and could be judged, 8 were right to.
public enum LostFunctionCheck {
    public static func diagnostics(request: String?, rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        // For another look only, `LookOnlyCheck` names more.
        guard !LookOnlyCheck.isAsked(request ?? ""), !StoredDataCheck.asksToRemove(RequestCheck.words(request ?? "")) else { return [] }
        let now = SwiftOutline.iPhoneFiles(under: rootURL)
        let old = now.map { (path: $0.path, text: savedFiles.contains($0.path) ? before($0.path) ?? $0.text : $0.text) }
        return findings(before: old, after: now).map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: nil, column: nil, message: $0.message)
        }
    }

    struct Finding: Equatable {
        let path: String, name: String, code: String

        var message: String {
            "前にあった「\(name)」が、アプリのどこからもできなくなっています。消すようには頼まれていないので、前と同じ操作でできるように、このファイルに戻してください。"
                + "ほかの所は変えないでください。前のコード:\n\(code)"
        }
    }

    /// What the code of a function looks like, and the words by which it is still offered in another form.
    private struct Function {
        let name: String, code: String, words: String?
    }

    private static let functions = [
        Function(name: "削除", code: #"\.onDelete\b|\brole\s*:\s*(ButtonRole)?\.destructive\b"#, words: "削除|消去|消す"),
        Function(name: "検索", code: #"\.searchable\b"#, words: "検索|探す"),
        Function(name: "共有", code: #"\bShareLink\b|\bUIActivityViewController\b"#, words: "共有"),
        Function(name: "写真を選ぶ", code: #"\bPhotosPicker\b|\.photosPicker\b|\bUIImagePickerController\b|\bPHPickerViewController\b"#, words: nil),
        Function(name: "引き下げて更新", code: #"\.refreshable\b"#, words: "更新|読み込み"),
        Function(name: "並べ替え", code: #"\.onMove\b"#, words: "並べ替え|並び"),
        Function(name: "通知", code: #"\bUNUserNotificationCenter\b"#, words: nil),
    ]

    static func findings(before: [(path: String, text: String)], after: [(path: String, text: String)]) -> [Finding] {
        let old = before.map { SwiftOutline(path: $0.path, text: $0.text) }, now = after.map { SwiftOutline(path: $0.path, text: $0.text) }
        let words = after.flatMap { LookOnlyCheck.words(in: $0.text) }
        return functions.compactMap { function in
            let had = old.filter { $0.matches(function.code) }
            guard !had.isEmpty, !now.contains(where: { $0.matches(function.code) }),
                  !words.contains(where: { word in function.words.map { word.range(of: $0, options: .regularExpression) != nil } ?? false }) else { return nil }
            // Put back where the thing itself was done, not where it was only asked for.
            let place = had.first { $0.matches(#"\.(delete|remove\w*)\s*\("#) } ?? had[0]
            return Finding(path: place.path, name: function.name, code: String(([place] + had.filter { $0.path != place.path })
                .flatMap { $0.uses(of: function.code) }.joined(separator: "\n").prefix(1_500)))
        }
    }
}

private extension SwiftOutline {
    /// The modifiers and buttons that hold this code, each with its closures, the outer one for both.
    func uses(of code: String) -> [String] {
        let around = calls(#"\.(swipeActions|contextMenu|toolbar|confirmationDialog|alert|onDelete|onMove|searchable|refreshable|photosPicker)\s*(?=[({])|\b(Button|ShareLink|PhotosPicker)\s*(?=[({])"#, in: 0..<count)
            .filter { matches(code, in: $0) }
        let outer = around.filter { one in !around.contains { $0 != one && $0.lowerBound <= one.lowerBound && $0.upperBound >= one.upperBound } }
        guard outer.isEmpty else { return outer.map { written(in: $0) } }
        let all = lines
        return Set(ranges(code).map { line(of: $0.range.location) }).sorted().map { all[$0 - 1].trimmingCharacters(in: .whitespaces) }
    }
}
