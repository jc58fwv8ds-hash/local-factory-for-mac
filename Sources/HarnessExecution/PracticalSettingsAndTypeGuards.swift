import Foundation

// MARK: - Settings surface guard

/// The persisted-settings surface of a source file: key constants,
/// choice lists, defaults, and storage-key literals. Changing or
/// removing an existing entry that the instruction never named is how
/// a task regresses behaviour it was not asked to touch, so the loop
/// rejects such batches deterministically and shows the diff. Adding
/// new entries is always allowed.
public enum PracticalSettingsSurface {
    /// identifier -> normalized literal text
    public static func extract(from source: String) -> [String: String] {
        var surface: [String: String] = [:]
        let assignment = try? NSRegularExpression(
            pattern: #"^\s*(?:@\w+\s+)?(?:public\s+|private\s+|fileprivate\s+|internal\s+)?(?:static\s+)?(?:let|var)\s+(\w*(?:[Kk]ey|[Cc]hoices?|[Dd]efaults?)\w*)\s*(?::[^=\n]+)?=\s*(.+)$"#)
        let fallback = try? NSRegularExpression(
            pattern: #"^\s*(?:public\s+|private\s+)?(?:static\s+)?(?:let|var)\s+(\w+)\s*:[^{]+\{\s*value\(\s*(\w*[Kk]ey)\s*,\s*([0-9][0-9._]*)\s*\)"#)
        let storageKey = try? NSRegularExpression(
            pattern: #"(?:@AppStorage|forKey:|object\(forKey:|set\([^)]*forKey:)\s*\(?\s*"([^"]+)""#)
        for line in source.components(separatedBy: "\n") {
            let range = NSRange(line.startIndex..., in: line)
            if let assignment,
               let match = assignment.firstMatch(in: line, range: range),
               let nameRange = Range(match.range(at: 1), in: line),
               let valueRange = Range(match.range(at: 2), in: line) {
                let value = normalize(String(line[valueRange]))
                if isLiteralOnly(value) {
                    surface[String(line[nameRange])] = value
                }
            }
            if let fallback,
               let match = fallback.firstMatch(in: line, range: range),
               let nameRange = Range(match.range(at: 1), in: line),
               let keyRange = Range(match.range(at: 2), in: line),
               let numberRange = Range(match.range(at: 3), in: line) {
                surface[String(line[nameRange])] =
                    "value(\(line[keyRange]), \(line[numberRange]))"
            }
            if let storageKey {
                for match in storageKey.matches(in: line, range: range) {
                    if let keyRange = Range(match.range(at: 1), in: line) {
                        let key = String(line[keyRange])
                        surface["@storage:\(key)"] = "\"\(key)\""
                    }
                }
            }
        }
        return surface
    }

    /// Human-readable violations: existing entries removed or changed
    /// without the instruction naming the identifier or the key value.
    public static func violations(
        before: String, after: String, instruction: String, path: String
    ) -> [String] {
        let oldSurface = extract(from: before)
        guard !oldSurface.isEmpty else { return [] }
        let newSurface = extract(from: after)
        var violations: [String] = []
        for identifier in oldSurface.keys.sorted() {
            let oldValue = oldSurface[identifier]!
            let newValue = newSurface[identifier]
            guard newValue != oldValue else { continue }
            let named = instruction.contains(identifier)
                || instruction.contains(oldValue.trimmingCharacters(
                    in: CharacterSet(charactersIn: "\"")))
                || (newValue.map {
                    instruction.contains($0.trimmingCharacters(
                        in: CharacterSet(charactersIn: "\"")))
                } ?? false)
            guard !named else { continue }
            violations.append(
                "\(path): 既存の設定 \(identifier) が \(oldValue) → "
                    + "\(newValue ?? "（削除）") に変わっている。"
                    + "依頼が名指ししていない既存キー・選択肢・既定値は変えないこと。"
                    + "新しい設定は追加で入れること")
        }
        return violations
    }

    private static func normalize(_ value: String) -> String {
        value
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " "))
    }

    /// Only literal right-hand sides count as settings surface; a
    /// computed expression is code, and the test gate judges it.
    private static func isLiteralOnly(_ value: String) -> Bool {
        var stripped = value
        // Remove string literals first (labels may contain anything).
        if let regex = try? NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#) {
            stripped = regex.stringByReplacingMatches(
                in: stripped,
                range: NSRange(stripped.startIndex..., in: stripped),
                withTemplate: "\"\"")
        }
        let allowed = CharacterSet(
            charactersIn: "0123456789._-+,()[]:\" \t")
            .union(.letters)
        // Letters are allowed only inside true/false/nil.
        let withoutKeywords = stripped
            .replacingOccurrences(of: "true", with: "")
            .replacingOccurrences(of: "false", with: "")
            .replacingOccurrences(of: "nil", with: "")
        return withoutKeywords.unicodeScalars.allSatisfy { allowed.contains($0) }
            && !withoutKeywords.contains(where: { $0.isLetter })
    }
}

// MARK: - Declared-type contract

/// After the core passes acceptance, its declared types are frozen as
/// the contract screen code may reference. A capitalized type name in
/// new code that is neither declared in the tree, defined in the same
/// batch, nor a known system type is an invention, and the batch is
/// handed back before it can break the build in several files at once.
public enum PracticalTypeContract {
    public static func unknownTypes(
        in source: String, declared: Set<String>
    ) -> [String] {
        let definedHere = PracticalDeclarationIndex.declaredTypeNames(in: source)
        var unknown: Set<String> = []
        let cleaned = strippingStringsAndComments(source)
        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![\w.])([A-Z][A-Za-z0-9_]*)\b"#)
        else { return [] }
        let range = NSRange(cleaned.startIndex..., in: cleaned)
        for match in regex.matches(in: cleaned, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: cleaned) else { continue }
            let name = String(cleaned[nameRange])
            if declared.contains(name) || definedHere.contains(name) { continue }
            if systemTypes.contains(name) { continue }
            if systemPrefixes.contains(where: { name.hasPrefix($0) }) { continue }
            // Single letters are generic parameters in practice.
            if name.count == 1 { continue }
            unknown.insert(name)
        }
        return unknown.sorted()
    }

    private static func strippingStringsAndComments(_ source: String) -> String {
        var result = source
        if let regex = try? NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "\"\"")
        }
        result = result.components(separatedBy: "\n").map { line in
            if let comment = line.range(of: "//") {
                return String(line[..<comment.lowerBound])
            }
            return line
        }.joined(separator: "\n")
        return result
    }

    private static let systemPrefixes = [
        "UI", "NS", "CG", "CA", "AV", "MK", "CL", "PH", "WK", "SK",
        "SCN", "AR", "HK", "UN", "IN", "CN", "EK", "MF", "QL", "SF",
    ]

    private static let systemTypes: Set<String> = [
        // Swift standard library
        "Array", "Bool", "Character", "ClosedRange", "Codable", "Comparable",
        "Decodable", "Dictionary", "Double", "Encodable", "Equatable",
        "Error", "Float", "Hashable", "Identifiable", "Int", "Int8", "Int16",
        "Int32", "Int64", "Never", "Optional", "Range", "Result", "Sendable",
        "Set", "String", "Substring", "UInt", "UInt8", "UInt16", "UInt32",
        "UInt64", "Void",
        // Foundation
        "Calendar", "Data", "Date", "DateFormatter", "DateInterval",
        "Decimal", "FileManager", "IndexPath", "JSONDecoder", "JSONEncoder",
        "Locale", "Notification", "NotificationCenter", "NumberFormatter",
        "ObjectIdentifier", "OperationQueue", "ProcessInfo", "RunLoop",
        "TimeInterval", "TimeZone", "Timer", "URL", "URLComponents",
        "URLRequest", "URLSession", "UUID", "UserDefaults",
        // SwiftUI / Observation / Combine staples
        "Alert", "Alignment", "Angle", "AnyView", "App", "Axis", "Binding",
        "Button", "Canvas", "Color", "ContentUnavailableView", "DatePicker",
        "DisclosureGroup", "Divider", "DragGesture", "DynamicTypeSize",
        "EdgeInsets", "Environment", "EnvironmentValues", "FocusState",
        "Font", "ForEach", "Form", "GeometryProxy", "GeometryReader",
        "GestureState", "Grid", "GridItem", "Group", "HStack", "Image",
        "Label", "LazyHGrid", "LazyHStack", "LazyVGrid", "LazyVStack",
        "Link", "List", "MagnificationGesture", "Menu", "NavigationLink",
        "NavigationPath", "NavigationStack", "Observable", "ObservableObject",
        "Path", "Picker", "ProgressView", "Published", "Rectangle",
        "RoundedRectangle", "RotationGesture", "Scene", "ScrollView",
        "SearchFieldPlacement", "Section", "SecureField", "ShareLink",
        "Sheet", "Slider", "Spacer", "State", "StateObject", "Stepper",
        "Tab", "TabView", "Table", "Text", "TextEditor", "TextField",
        "TimelineView", "Toggle", "ToolbarItem", "ToolbarItemGroup",
        "VStack", "View", "ViewBuilder", "WindowGroup", "ZStack",
        // Framework module names (import lines) and more SwiftUI
        "AppKit", "Bindable", "Combine", "Foundation", "Observation",
        "SwiftData", "SwiftUI", "UIKit", "XCTest",
        "AnyLayout", "EditButton", "Gauge", "GridRow", "LabeledContent",
        "Map", "Marker", "NavigationSplitView", "PhotosPicker",
        "SortOrder", "TableColumn", "ViewThatFits",
        // Charts / others commonly referenced without declaration
        "AxisMarks", "BarMark", "Chart", "LineMark", "PointMark",
        "RuleMark", "SectorMark",
    ]
}

// MARK: - Edit anchor diagnostics (rejected-edit repeats)

/// When a find/replace anchor misses (0 or >1 occurrences), the old
/// feedback only said "make find occur exactly once; re-observe".
/// A deterministic model then re-guessed a near-identical anchor and
/// burned the rejection budget (measured 2026-12-17/18). This returns
/// the concrete evidence instead: occurrence line numbers when the
/// anchor is ambiguous, and the exact nearest lines (token overlap,
/// whitespace-normalised) when it is absent, so the next submission
/// copies a real anchor instead of inventing one. Mechanical only;
/// it never chooses the edit.
public enum PracticalAnchorDiagnostics {
    public static func diagnose(content: String, find: String) -> String {
        let lines = content.components(separatedBy: "\n")
        let occurrences = content.components(separatedBy: find).count - 1
        if occurrences > 1 {
            var hits: [String] = []
            var searchFrom = content.startIndex
            while hits.count < 8,
                  let range = content.range(of: find, range: searchFrom..<content.endIndex) {
                let lineNo = content[..<range.lowerBound]
                    .components(separatedBy: "\n").count
                let text = lineNo <= lines.count ? lines[lineNo - 1] : ""
                hits.append("  L\(lineNo): \(String(text.prefix(160)))")
                searchFrom = range.upperBound
            }
            return "find は \(occurrences) 回現れる。出現箇所:\n"
                + hits.joined(separator: "\n")
                + "\n前後の行を含めて find を伸ばし、1箇所だけに一致させること。"
        }
        // Absent: rank lines by shared word tokens with the anchor.
        func tokens(_ s: String) -> Set<String> {
            Set(s.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 2 })
        }
        let wanted = tokens(find)
        guard !wanted.isEmpty else {
            return "find は現在のファイルに無い。対象を観測して正確な文字列を使うこと。"
        }
        var scoredAll: [(index: Int, line: String, score: Int)] = []
        for (index, line) in lines.enumerated() {
            let score = tokens(line).intersection(wanted).count
            if score > 0 { scoredAll.append((index, line, score)) }
        }
        scoredAll.sort {
            $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index
        }
        let scored = Array(scoredAll.prefix(3))
        if scored.isEmpty {
            return "find は現在のファイルに無く、似た行も無い。"
                + "対象ファイル・対象箇所の取り違えを疑い、観測し直すこと。"
        }
        let nearest = scored.map {
            "  L\($0.index + 1): \(String($0.line.prefix(200)))"
        }.joined(separator: "\n")
        return "find は現在のファイルに無い。最も近い実際の行:\n" + nearest
            + "\n上の正確な文字列（空白・記号含む）を find に使うこと。"
            + "推測で書き換えた anchor を再提出しないこと。"
    }

    /// Semantic fingerprint of an edit batch for repeat detection:
    /// JSON formatting / key order / surrounding prose must not hide
    /// that the same rejected edits were resubmitted.
    public static func fingerprint(
        edits: [(path: String, find: String?, replace: String?, content: String?)]
    ) -> String {
        edits.map {
            [$0.path, $0.find ?? "", $0.replace ?? "",
             String(($0.content ?? "").prefix(200))].joined(separator: "\u{1}")
        }.sorted().joined(separator: "\u{2}")
    }
}
