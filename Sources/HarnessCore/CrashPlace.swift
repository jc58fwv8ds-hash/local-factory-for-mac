import Foundation

/// The project's line behind a crash that ended the tests (2026-12-24: 「SwiftData/DataUtilities.swift:85: Fatal error:
/// Couldn't find \Plant.nextWateringDate on Plant with fields […]」 named only Apple's file, so twelve repairs went to
/// files that never touched it, while the `@Query(sort: \Plant.nextWateringDate)` stayed).
public enum CrashPlace {
    static let crash = try! NSRegularExpression(pattern: #"(?:([^\s/]+)/)?([^\s/]+\.swift):(\d+): Fatal error:? ?(.*)$"#)
    /// Modules whose files can have the name of a file of the project.
    static let appleModules: Set = ["Swift", "SwiftUI", "SwiftUICore", "SwiftData", "Foundation", "Combine", "Observation", "Testing", "_Concurrency"]

    public static func diagnostics(output: String, rootURL: URL, kind: ProjectValidationKind) -> [BuildFailureDiagnostic] {
        let files = TestFailureAnalyzer.swiftFiles(under: rootURL).sorted { ($0.contains("Tests/") ? 1 : 0, $0) < ($1.contains("Tests/") ? 1 : 0, $1) }
        var found: [BuildFailureDiagnostic] = []
        for line in output.components(separatedBy: "\n") where line.contains("Fatal error") {
            guard let match = crash.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
            let parts = (1...4).map { Range(match.range(at: $0), in: line).map { String(line[$0]) } ?? "" }
            let place: (path: String, line: Int)
            if !appleModules.contains(parts[0]), let path = files.first(where: { ($0 as NSString).lastPathComponent == parts[1] }) {
                place = (path, Int(parts[2]) ?? 1)
            } else if let use = use(ofKeyPathIn: parts[3], files: files, rootURL: rootURL) {
                place = use
            } else { continue }
            let diagnostic = BuildFailureDiagnostic(validationKind: kind, relativePath: place.path, line: place.line, column: nil,
                                                    message: "ここでアプリが落ちました: " + String(shortened(parts[3]).prefix(600)))
            // The same crash is written once to the error output and once to the system's log.
            if !found.contains(diagnostic) { found.append(diagnostic) }
        }
        return found
    }

    /// The first line that uses the key path the message begins with: a query's before any other, since the framework read it there.
    static func use(ofKeyPathIn message: String, files: [String], rootURL: URL) -> (path: String, line: Int)? {
        guard let range = message.range(of: #"\\\w+\.\w+"#, options: .regularExpression) else { return nil }
        let name = message[range].dropFirst().split(separator: ".")
        let pattern = #"\\(\#(name[0]))?\.\#(name[1])\b"#
        var uses: [(path: String, line: Int, inQuery: Bool)] = []
        for path in files {
            guard let text = try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated()
            where line.range(of: pattern, options: .regularExpression) != nil {
                uses.append((path, index + 1, ["@Query", "SortDescriptor", "FetchDescriptor"].contains { line.contains($0) }))
            }
        }
        return (uses.first(where: \.inQuery) ?? uses.first).map { ($0.path, $0.line) }
    }

    /// SwiftData lists every stored property with four values each; only the names help.
    static func shortened(_ message: String) -> String {
        guard let start = message.range(of: " with fields [") else { return message }
        let names = TypeCheckTimeoutHints.matches(#"\(name: "(\w+)""#, in: String(message[start.upperBound...]))
        return names.isEmpty ? message : message[..<start.lowerBound] + " with fields " + names.joined(separator: ", ")
    }
}
