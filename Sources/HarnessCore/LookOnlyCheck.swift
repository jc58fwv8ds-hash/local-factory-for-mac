import Foundation

/// A request for another look only: what a person can do and read in the app must still be there afterwards (2026-12-23: told
/// 「機能は変えないで」, the plan for a new design took the list for a scroll view, and deleting by swipe was gone; the slider became
/// a stepper and 「水をあげた」 「水あげた」).
public enum LookOnlyCheck {
    /// Goes with a request that asks for a look and nothing else.
    public static let mark = "見た目だけを変える依頼です。"

    public static func isAsked(_ request: String) -> Bool {
        request.range(of: #"(見た目|外観|デザイン)だけ"#, options: .regularExpression) != nil
    }

    /// The parts and words of `before` that are in `after` no more, for the writer. `elsewhere`: the run's other files, before
    /// and after; what moved there is not lost.
    public static func lost(before: String, after: String, elsewhere: [(before: String, after: String)] = []) -> [String] {
        let (old, new) = (SwiftOutline(path: "", text: before), SwiftOutline(path: "", text: after))
        let others = elsewhere.map { (SwiftOutline(path: "", text: $0.before), SwiftOutline(path: "", text: $0.after)) }
        let parts = parts.filter { part in
            let gained = others.reduce(0) { $0 + $1.1.occurrences(of: part.pattern) - $1.0.occurrences(of: part.pattern) }
            return old.occurrences(of: part.pattern) > new.occurrences(of: part.pattern) + max(0, gained)
        }.map(\.name)
        let kept = elsewhere.reduce(into: Set(words(in: after))) { $0.formUnion(words(in: $1.after)) }
        return parts + words(in: before).filter { !kept.contains($0) }.map { "「\($0)」" }
    }

    public static func message(_ lost: [String]) -> String {
        "見た目だけを変える依頼なのに、前にあった次のものが無くなっています: " + lost.prefix(8).joined(separator: "、")
            + "。部品の種類と数、操作、文言は前のまま一つ残らず残し、色・書体・余白・枠・角だけを変えてください。"
    }

    /// The same, at the end, over all a run saved: a repair can lose something as well.
    public static func diagnostics(request: String?, rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        guard let request, isAsked(request) else { return [] }
        let files = Array(Set(savedFiles)).sorted().filter { $0.hasSuffix(".swift") && !$0.contains("Tests/") }.map { path in
            (path: path, before: before(path) ?? "", after: (try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8)) ?? "")
        }
        return files.compactMap { file in
            let lost = lost(before: file.before, after: file.after, elsewhere: files.filter { $0.path != file.path }.map { ($0.before, $0.after) })
            return lost.isEmpty ? nil : BuildFailureDiagnostic(validationKind: .build, relativePath: file.path, line: nil, column: nil, message: message(lost))
        }
    }

    private static let parts: [(name: String, pattern: String)] = [
        "Button", "NavigationLink", "Link", "Menu", "ShareLink", "PhotosPicker", "TextField", "SecureField", "TextEditor", "Slider", "Stepper", "Toggle",
        "Picker", "DatePicker", "ColorPicker", "List", "Form", "ContentUnavailableView",
    ].map { ($0, "\\b\($0)\\s*(<[^>(]*>)?\\s*[({]") } + [
        "swipeActions", "onDelete", "onMove", "contextMenu", "confirmationDialog", "alert", "sheet", "fullScreenCover", "popover", "toolbar",
        "searchable", "refreshable", "onTapGesture", "onLongPressGesture", "disabled", "navigationTitle",
    ].map { (".\($0)", "\\.\($0)\\s*[({]") }

    /// The strings of a file a person may read or the app may keep its data by; what is put in at run time as `\()`. Names of
    /// pictures, colours and fonts belong to the look.
    static func words(in text: String) -> [String] {
        let all = Array(text.components(separatedBy: "\n#Preview")[0])
        var found: [String] = [], index = 0
        func at(_ place: Int) -> Character? { place < all.count ? all[place] : nil }
        /// From behind the opening quotes to behind the closing ones.
        func literal(isLong: Bool) -> String {
            var word = ""
            while let character = at(index) {
                if character == "\\", at(index + 1) == "(" {
                    index += 2
                    word += "\\()"
                    skipInsert()
                } else if character == "\\" {
                    word += String(all[index..<min(index + 2, all.count)])
                    index += 2
                } else if character == "\"", !isLong || (at(index + 1) == "\"" && at(index + 2) == "\"") {
                    index += isLong ? 3 : 1
                    return word
                } else if character == "\n", !isLong {
                    return word
                } else {
                    word.append(character)
                    index += 1
                }
            }
            return word
        }
        func skipInsert() {
            var depth = 1
            while depth > 0, let character = at(index) {
                index += 1
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 } else if character == "\"" { keep(literal(isLong: false), after: "") }
            }
        }
        func keep(_ word: String, after code: String) {
            let isLook = code.range(of: #"(systemName|systemImage|named)\s*:\s*$|\b(custom|Color|Image|UIColor|UIFont)\(\s*$"#, options: .regularExpression) != nil
            if !isLook, word.contains(where: \.isLetter), !found.contains(word) { found.append(word) }
        }
        while let character = at(index) {
            if character == "/", at(index + 1) == "/" {
                while let next = at(index), next != "\n" { index += 1 }
            } else if character == "/", at(index + 1) == "*" {
                while at(index) != nil, !(at(index) == "*" && at(index + 1) == "/" ) { index += 1 }
                index += 2
            } else if character == "\"" {
                let code = String(all[max(0, index - 24)..<index]), isLong = at(index + 1) == "\"" && at(index + 2) == "\""
                index += isLong ? 3 : 1
                keep(literal(isLong: isLong), after: code)
            } else {
                index += 1
            }
        }
        return found
    }
}
