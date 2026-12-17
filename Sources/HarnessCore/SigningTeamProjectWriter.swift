import Foundation

/// Writes the Mac's own development team into a project that names none (2026-12-16, the user: pressing install must
/// finish the install, including a project whose team was never set). This is the same edit Xcode's team picker makes:
/// DEVELOPMENT_TEAM in every automatic-signing target's Debug and Release settings. A project that already names a
/// different team, a manual-signing configuration, and a file without the automatic-signing anchor are left untouched;
/// the caller then falls back to passing the team on the xcodebuild command line, as before.
public enum SigningTeamProjectWriter {
    /// Writes `team` into the project at `containerURL` (an .xcodeproj, or an .xcworkspace whose projects under
    /// `rootURL` are written). Returns true when a project file was changed.
    @discardableResult
    public static func write(team: String, containerURL: URL, rootURL: URL) -> Bool {
        guard SigningTeamDetector.isTeamIdentifier(team) else { return false }
        return projectFiles(containerURL: containerURL, rootURL: rootURL)
            .map { write(team: team, projectFile: $0) }
            .contains(true)
    }

    static func projectFiles(containerURL: URL, rootURL: URL) -> [URL] {
        if containerURL.pathExtension == "xcodeproj" {
            return [containerURL.appendingPathComponent("project.pbxproj")]
        }
        // A workspace names its projects elsewhere; the ones inside this root are the installable app's.
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            let depth = url.pathComponents.count - rootURL.pathComponents.count
            if depth > 3 { enumerator.skipDescendants(); continue }
            if url.pathExtension == "xcodeproj" {
                files.append(url.appendingPathComponent("project.pbxproj"))
                enumerator.skipDescendants()
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    @discardableResult
    static func write(team: String, projectFile: URL) -> Bool {
        guard let text = try? String(contentsOf: projectFile, encoding: .utf8),
              let updated = transformedProjectText(text, team: team) else { return false }
        return (try? updated.write(to: projectFile, atomically: true, encoding: .utf8)) != nil
    }

    /// The project text with DEVELOPMENT_TEAM inserted into every automatic-signing build-settings block that lacks
    /// one (an empty value counts as lacking), or nil when nothing may or need change: no automatic anchor, a manual
    /// block only, another team already named anywhere, or the team already everywhere it belongs (idempotent).
    static func transformedProjectText(_ text: String, team: String) -> String? {
        guard SigningTeamDetector.isTeamIdentifier(team) else { return nil }
        // Another team's project is not ours to re-sign.
        for value in settingValues(named: "DEVELOPMENT_TEAM", in: text)
        where !value.isEmpty && value != team {
            return nil
        }
        var result = text
        var changed = false
        // Back to front, so earlier ranges stay valid while inserting.
        for block in buildSettingsBlocks(in: text).reversed() {
            let body = String(text[block])
            guard body.contains("CODE_SIGN_STYLE = Automatic;") else { continue }
            if let empty = body.range(of: #"DEVELOPMENT_TEAM = "";"#, options: .regularExpression) {
                let lower = result.index(result.startIndex,
                                         offsetBy: text.distance(from: text.startIndex, to: block.lowerBound)
                                             + body.distance(from: body.startIndex, to: empty.lowerBound))
                let upper = result.index(lower, offsetBy: body.distance(from: empty.lowerBound, to: empty.upperBound))
                result.replaceSubrange(lower..<upper, with: "DEVELOPMENT_TEAM = \(team);")
                changed = true
            } else if !body.contains("DEVELOPMENT_TEAM") {
                guard let anchor = body.range(of: "CODE_SIGN_STYLE = Automatic;") else { continue }
                let lineStart = body[..<anchor.lowerBound].lastIndex(of: "\n")
                    .map { body.index(after: $0) } ?? body.startIndex
                var indent = String(body[lineStart..<anchor.lowerBound])
                if indent.trimmingCharacters(in: .whitespaces).isEmpty == false {
                    // Single-line block: the anchor is not at a line start,
                    // so the prefix is code, not indentation. Copying it
                    // would duplicate "buildSettings = {" and corrupt the
                    // project (2026-12-17, scaffolded app install).
                    indent = "\t\t\t\t"
                }
                let insertion = "\n\(indent)DEVELOPMENT_TEAM = \(team);"
                let at = result.index(result.startIndex,
                                      offsetBy: text.distance(from: text.startIndex, to: block.lowerBound)
                                          + body.distance(from: body.startIndex, to: anchor.upperBound))
                result.insert(contentsOf: insertion, at: at)
                changed = true
            }
        }
        return changed ? result : nil
    }

    private static func settingValues(named name: String, in text: String) -> [String] {
        let pattern = "\(name) = \"?([A-Za-z0-9]*)\"?;"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// The ranges of every `buildSettings = { ... };` block, braces matched outside quoted strings.
    private static func buildSettingsBlocks(in text: String) -> [Range<String.Index>] {
        var blocks: [Range<String.Index>] = []
        var search = text.startIndex
        while let marker = text.range(of: "buildSettings = {", range: search..<text.endIndex) {
            var depth = 1
            var index = marker.upperBound
            var inQuotes = false
            while index < text.endIndex, depth > 0 {
                let character = text[index]
                if character == "\"" { inQuotes.toggle() }
                if !inQuotes {
                    if character == "{" { depth += 1 }
                    if character == "}" { depth -= 1 }
                }
                index = text.index(after: index)
            }
            guard depth == 0 else { break }
            blocks.append(marker.lowerBound..<index)
            search = index
        }
        return blocks
    }
}
