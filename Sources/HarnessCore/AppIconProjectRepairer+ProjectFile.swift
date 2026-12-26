import Foundation

extension AppIconProjectRepairer {
    // MARK: - project.pbxproj setting

    /// The project text with ASSETCATALOG_COMPILER_APPICON_NAME inserted into every app target's
    /// build-settings block that lacks a non-empty one, or nil when nothing may or need change
    /// (idempotent; a name already chosen anywhere in a block is left alone).
    static func transformedProjectText(_ text: String, iconName: String) -> String? {
        transformedProjectText(text, project: ProjectFile(text: text), iconName: iconName)
    }

    // Was `private`: called from AppIconProjectRepairer.swift's own repairProject(), which moved to this
    // file's sibling and needs it across the file boundary a `private` (file-scoped) method cannot cross.
    static func transformedProjectText(_ text: String, project: ProjectFile,
                                       iconName: String) -> String? {
        var blocks = project.appTargets.flatMap(\.buildSettingsRanges)
        if blocks.isEmpty {
            // No recognizable app target (a hand-written project file): every block that carries a
            // bundle identifier is an app block, except a test target's.
            blocks = project.allBuildSettingsRanges.filter { range in
                let body = String(text[range])
                guard let bundle = ProjectFile.value(of: "PRODUCT_BUNDLE_IDENTIFIER", in: body)
                else { return false }
                return !ProjectFile.isTestBundleIdentifier(bundle)
                    && !body.contains("TEST_HOST") && !body.contains("TEST_TARGET_NAME")
            }
        }
        var result = text
        var changed = false
        // Back to front, so earlier ranges stay valid while inserting.
        for block in blocks.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            let body = String(text[block])
            if let existing = ProjectFile.value(of: "ASSETCATALOG_COMPILER_APPICON_NAME", in: body),
               !existing.isEmpty {
                continue
            }
            let blockOffset = text.distance(from: text.startIndex, to: block.lowerBound)
            if let empty = body.range(
                of: #"ASSETCATALOG_COMPILER_APPICON_NAME = ("")?;"#, options: .regularExpression) {
                let lower = result.index(result.startIndex,
                                         offsetBy: blockOffset
                                             + body.distance(from: body.startIndex, to: empty.lowerBound))
                let upper = result.index(lower, offsetBy: body.distance(from: empty.lowerBound,
                                                                        to: empty.upperBound))
                result.replaceSubrange(lower..<upper,
                                       with: "ASSETCATALOG_COMPILER_APPICON_NAME = \(iconName);")
                changed = true
            } else if !body.contains("ASSETCATALOG_COMPILER_APPICON_NAME") {
                // Anchor on the bundle identifier line, as Xcode's own edits sit among the product
                // settings; fall back to the top of the block.
                let anchor = body.range(of: #"PRODUCT_BUNDLE_IDENTIFIER = [^;]+;"#,
                                        options: .regularExpression)
                    ?? body.range(of: "buildSettings = {")
                guard let anchor else { continue }
                let lineStart = body[..<anchor.lowerBound].lastIndex(of: "\n")
                    .map { body.index(after: $0) } ?? body.startIndex
                var indent = String(body[lineStart..<anchor.lowerBound])
                if indent.trimmingCharacters(in: .whitespaces).isEmpty == false {
                    indent = "\t\t\t\t"
                }
                if anchor.lowerBound == body.range(of: "buildSettings = {")?.lowerBound {
                    indent += "\t"
                }
                let at = result.index(result.startIndex,
                                      offsetBy: blockOffset
                                          + body.distance(from: body.startIndex, to: anchor.upperBound))
                result.insert(contentsOf: "\n\(indent)ASSETCATALOG_COMPILER_APPICON_NAME = \(iconName);",
                              at: at)
                changed = true
            }
        }
        return changed ? result : nil
    }

    // MARK: - project.pbxproj reading

    /// The parts of a project file the repair needs: app targets with their synchronized source
    /// folders and build-settings blocks. Parsed as text, like SigningTeamProjectWriter, so the
    /// file's own formatting and unrelated settings survive untouched.
    struct ProjectFile {
        struct Target {
            var name: String
            var isWatch: Bool
            var synchronizedPaths: [String]
            var buildSettingsRanges: [Range<String.Index>]

            /// The folder this target's own sources live in: the synchronized group named after the
            /// target, else one no other app target shares (SharedAudio and friends belong to every
            /// target and must not receive the catalog).
            func sourceFolder(rootURL: URL, among targets: [Target]) -> URL? {
                let existing = synchronizedPaths
                    .map { rootURL.appendingPathComponent($0, isDirectory: true) }
                    .filter { FileManager.default.fileExists(atPath: $0.path) }
                if let named = existing.first(where: { $0.lastPathComponent == name }) {
                    return named
                }
                let shared = Set(targets.filter { $0.name != name }
                    .flatMap(\.synchronizedPaths))
                return existing.first {
                    !shared.contains($0.path.replacingOccurrences(of: rootURL.path + "/", with: ""))
                        && !$0.lastPathComponent.hasPrefix("Shared")
                } ?? existing.first { !$0.lastPathComponent.hasPrefix("Shared") }
            }
        }

        var appTargets: [Target] = []
        var allBuildSettingsRanges: [Range<String.Index>] = []

        init(text: String) {
            let objects = Self.objects(in: text)
            var groupPaths: [String: String] = [:]
            var configurationLists: [String: [String]] = [:]
            var configurations: [String: Range<String.Index>] = [:]
            for object in objects {
                switch object.isa {
                case "PBXFileSystemSynchronizedRootGroup":
                    if let path = Self.value(of: "path", in: object.body) {
                        groupPaths[object.id] = path
                    }
                case "XCConfigurationList":
                    configurationLists[object.id] = Self.listIDs(of: "buildConfigurations",
                                                                in: object.body)
                case "XCBuildConfiguration":
                    if let range = Self.buildSettingsRange(in: text, objectRange: object.range) {
                        configurations[object.id] = range
                        allBuildSettingsRanges.append(range)
                    }
                default:
                    break
                }
            }
            for object in objects where object.isa == "PBXNativeTarget" {
                let productType = Self.value(of: "productType", in: object.body) ?? ""
                guard productType == "com.apple.product-type.application" else { continue }
                let ranges = (Self.value(of: "buildConfigurationList", in: object.body)
                    .flatMap { $0.split(separator: " ").first.map(String.init) }
                    .flatMap { configurationLists[$0] } ?? [])
                    .compactMap { configurations[$0] }
                let settings = ranges.map { String(text[$0]) }.joined(separator: "\n")
                let bundle = Self.value(of: "PRODUCT_BUNDLE_IDENTIFIER", in: settings) ?? ""
                let isWatch = settings.contains("SDKROOT = watchos;")
                    || settings.contains("watchos")
                        && (Self.value(of: "SUPPORTED_PLATFORMS", in: settings) ?? "").contains("watchos")
                    || bundle.contains("watchkitapp")
                    || (Self.value(of: "TARGETED_DEVICE_FAMILY", in: settings) ?? "")
                        .split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "4" }
                appTargets.append(Target(
                    name: Self.value(of: "name", in: object.body) ?? "",
                    isWatch: isWatch,
                    synchronizedPaths: Self.listIDs(of: "fileSystemSynchronizedGroups",
                                                    in: object.body)
                        .compactMap { groupPaths[$0] },
                    buildSettingsRanges: ranges))
            }
        }

        static func isTestBundleIdentifier(_ bundle: String) -> Bool {
            bundle.hasSuffix(".tests") || bundle.hasSuffix(".uitests")
                || bundle.contains(".tests.") || bundle.contains(".uitests.")
        }

        /// `key = value;` in a block, unquoted and trimmed, or nil when absent.
        static func value(of key: String, in body: String) -> String? {
            let pattern = "(?:^|[\\s{])\(key) = (?:\"([^\"]*)\"|([^;]+));"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: body,
                                               range: NSRange(body.startIndex..., in: body))
            else { return nil }
            for group in [1, 2] {
                if let range = Range(match.range(at: group), in: body) {
                    return String(body[range]).trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }

        /// The object ids in `key = ( ID /* comment */, ... );`.
        private static func listIDs(of key: String, in body: String) -> [String] {
            guard let start = body.range(of: "\(key) = ("),
                  let end = body.range(of: ");", range: start.upperBound..<body.endIndex)
            else { return [] }
            let list = String(body[start.upperBound..<end.lowerBound])
            guard let regex = try? NSRegularExpression(pattern: #"[A-Za-z0-9]{8,}"#) else { return [] }
            return regex.matches(in: list, range: NSRange(list.startIndex..., in: list))
                .compactMap { Range($0.range, in: list).map { String(list[$0]) } }
        }

        private struct Object {
            var id: String
            var isa: String
            var body: String
            var range: Range<String.Index>
        }

        /// Every `ID /* name */ = { ... };` object, braces matched outside quoted strings.
        private static func objects(in text: String) -> [Object] {
            guard let regex = try? NSRegularExpression(
                pattern: #"(?m)^[ \t]*([A-Za-z0-9]{8,})(?:[ \t]*/\*[^*]*\*/)?[ \t]*=[ \t]*\{"#)
            else { return [] }
            var objects: [Object] = []
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let idRange = Range(match.range(at: 1), in: text),
                      let whole = Range(match.range, in: text) else { continue }
                var depth = 1
                var index = whole.upperBound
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
                guard depth == 0 else { continue }
                let range = whole.lowerBound..<index
                let body = String(text[range])
                objects.append(Object(id: String(text[idRange]),
                                      isa: value(of: "isa", in: body) ?? "",
                                      body: body, range: range))
            }
            return objects
        }

        /// The `buildSettings = { ... }` range inside one XCBuildConfiguration object.
        private static func buildSettingsRange(in text: String,
                                               objectRange: Range<String.Index>) -> Range<String.Index>? {
            guard let marker = text.range(of: "buildSettings = {", range: objectRange) else { return nil }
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
            guard depth == 0 else { return nil }
            return marker.lowerBound..<index
        }
    }
}
