import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Deterministic repair for an icon-less project, run before the install guard stops the install
/// (2026-12-16: Personal Memory's iOS target had an empty AppIcon.appiconset, no
/// ASSETCATALOG_COMPILER_APPICON_NAME, and no catalog at all on the Watch side, while the designated
/// 1024×1024 image sat unused at CalendarAssistant/Support/AppIcon.png — so it installed with a blank
/// icon). When the project already carries an AppIcon.png somewhere, this puts it where Xcode needs it:
/// an AppIcon.appiconset in each app target's asset catalog (creating Assets.xcassets in the target's
/// synchronized source folder when there is none, Watch target included) and the
/// ASSETCATALOG_COMPILER_APPICON_NAME setting in the app targets' Debug/Release settings, in the same
/// manner as SigningTeamProjectWriter. It never invents an image: with no AppIcon.png in the project it
/// changes nothing and the guard stops the install as before. An icon set that already holds an image,
/// and a setting that already names an icon, are left untouched; unrelated files are never deleted.
///
/// Icon material follows Apple's specification (2026-12-17: Personal Memory's designated image was
/// itself full-bleed, but the copy placed in the catalog carried a 100px transparent margin and
/// baked-in rounded corners, so iOS masked it a second time and the home screen showed a white
/// border with cut corners). Material must be a 1024×1024 square, full-bleed, with no transparency
/// and no rounded corners or margin of its own — iOS applies the corner mask. An image that breaks
/// that specification (transparent margin/corners, semi-transparent pixels, wrong size or aspect)
/// is normalized deterministically: the transparent border is cropped away and the picture is drawn
/// opaque to all four edges, corners filled from the picture itself, never white. This is the one
/// exception to "never overwrite an existing icon": a specification-compliant icon is never touched,
/// and normalization preserves the picture — it removes only the margin/transparency Apple forbids.
/// The caller re-runs AppIconInstallGuard.projectProblem afterwards and only proceeds when it passes.
public enum AppIconProjectRepairer {
    /// Repairs the project at `containerURL` (an .xcodeproj, or an .xcworkspace whose projects under
    /// `rootURL` are repaired) for the given icon name (nil/empty means the setting is missing and
    /// "AppIcon" is written). Returns true when anything was changed.
    @discardableResult
    public static func repair(rootURL: URL, containerURL: URL, appIconName: String?) -> Bool {
        repair(rootURL: rootURL, containerURL: containerURL, appIconNames: [appIconName])
    }

    /// As above, for an install whose platforms name different icons: every named set is ensured in
    /// every app target's catalog, so whichever platform builds, its icon is present.
    @discardableResult
    public static func repair(rootURL: URL, containerURL: URL, appIconNames: [String?]) -> Bool {
        let names = normalizedNames(appIconNames)
        guard let source = sourceIcon(under: rootURL) else { return false }
        var changed = false
        for projectFile in SigningTeamProjectWriter.projectFiles(containerURL: containerURL, rootURL: rootURL) {
            changed = repairProject(projectFile: projectFile, rootURL: rootURL,
                                    source: source, iconNames: names) || changed
        }
        return changed
    }

    private static func normalizedNames(_ appIconNames: [String?]) -> [String] {
        var names: [String] = []
        for name in appIconNames {
            guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty, !names.contains(trimmed) else { continue }
            names.append(trimmed)
        }
        return names.isEmpty ? ["AppIcon"] : names
    }

    // MARK: - Source image

    /// The shallowest AppIcon.png in the project, or nil. Build products and dependency folders are
    /// excluded, so a stale icon inside a built .app or a Builds/ backup is never picked up; an icon
    /// already inside an .appiconset counts (it can fill the Watch side), but loses to a designated
    /// image at the same depth.
    static func sourceIcon(under rootURL: URL) -> URL? {
        let excluded: Set<String> = ["Builds", ".git", "DerivedData", ".build", "build",
                                     "node_modules", "Pods"]
        var candidates: [(depth: Int, inIconSet: Bool, url: URL)] = []
        var queue: [(url: URL, depth: Int)] = [(rootURL, 0)]
        var visited = 0
        while !queue.isEmpty, visited <= 20_000 {
            let (directory, depth) = queue.removeFirst()
            let entries = ((try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles])) ?? [])
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for url in entries {
                visited += 1
                let name = url.lastPathComponent
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if !isDirectory, name == "AppIcon.png",
                   ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 {
                    candidates.append((depth + 1,
                                       directory.pathExtension == "appiconset",
                                       url))
                    continue
                }
                guard isDirectory, depth < 8, !excluded.contains(name),
                      !name.hasSuffix(".app"), !name.hasSuffix(".xcodeproj"),
                      !name.hasSuffix(".xcworkspace")
                else { continue }
                queue.append((url, depth + 1))
            }
        }
        return candidates
            .sorted { ($0.depth, $0.inIconSet ? 1 : 0, $0.url.path)
                < ($1.depth, $1.inIconSet ? 1 : 0, $1.url.path) }
            .first?.url
    }

    // MARK: - One project file

    private static func repairProject(projectFile: URL, rootURL: URL,
                                      source: URL, iconNames: [String]) -> Bool {
        guard let text = try? String(contentsOf: projectFile, encoding: .utf8) else { return false }
        let project = ProjectFile(text: text)
        var changed = false

        // Catalogs: one per app target, in that target's own source folder when it has one, so the
        // synchronized group actually carries the catalog into that target's build (the Watch target
        // cannot see the iPhone target's folder). A target without a known folder reuses an existing
        // catalog elsewhere in the project instead of creating one Xcode would not build.
        let targets = project.appTargets
        if targets.isEmpty {
            if let catalog = existingCatalogs(under: rootURL).first {
                changed = ensureIconSets(in: catalog, source: source,
                                         iconNames: iconNames, isWatch: false) || changed
            }
        } else {
            for target in targets {
                if let folder = target.sourceFolder(rootURL: rootURL, among: targets) {
                    let catalog = folder.appendingPathComponent("Assets.xcassets", isDirectory: true)
                    changed = ensureIconSets(in: catalog, source: source,
                                             iconNames: iconNames, isWatch: target.isWatch) || changed
                } else if let catalog = existingCatalogs(under: rootURL).first {
                    changed = ensureIconSets(in: catalog, source: source,
                                             iconNames: iconNames, isWatch: target.isWatch) || changed
                }
            }
        }

        // The setting, in the app targets' Debug/Release blocks only (never a test target's, never
        // over a name someone already chose).
        if let updated = transformedProjectText(text, project: project, iconName: iconNames[0]),
           (try? updated.write(to: projectFile, atomically: true, encoding: .utf8)) != nil {
            changed = true
        }
        return changed
    }

    /// Existing asset catalogs under the project, shallowest first, build products excluded.
    private static func existingCatalogs(under rootURL: URL) -> [URL] {
        let excluded: Set<String> = ["Builds", ".git", "DerivedData", ".build", "build",
                                     "node_modules", "Pods"]
        var catalogs: [URL] = []
        var queue: [(url: URL, depth: Int)] = [(rootURL, 0)]
        var visited = 0
        while !queue.isEmpty, visited <= 20_000 {
            let (directory, depth) = queue.removeFirst()
            let entries = ((try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])) ?? [])
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for url in entries {
                visited += 1
                let name = url.lastPathComponent
                if name.hasSuffix(".xcassets") {
                    catalogs.append(url)
                    continue
                }
                guard depth < 6, !excluded.contains(name),
                      !name.hasSuffix(".app"), !name.hasSuffix(".xcodeproj"),
                      !name.hasSuffix(".xcworkspace"),
                      (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                else { continue }
                queue.append((url, depth + 1))
            }
        }
        return catalogs
    }

    // MARK: - Asset catalog

    /// Ensures each named icon set in `catalog` holds the source image, creating the catalog and sets
    /// as needed. A set that already holds a usable image is left exactly as it is.
    private static func ensureIconSets(in catalog: URL, source: URL,
                                       iconNames: [String], isWatch: Bool) -> Bool {
        let manager = FileManager.default
        var changed = false
        if !manager.fileExists(atPath: catalog.path) {
            guard (try? manager.createDirectory(at: catalog, withIntermediateDirectories: true)) != nil
            else { return false }
            changed = true
        }
        let catalogContents = catalog.appendingPathComponent("Contents.json")
        if !manager.fileExists(atPath: catalogContents.path) {
            changed = write(#"{"info":{"author":"xcode","version":1}}"# + "\n",
                            to: catalogContents) || changed
        }
        for name in iconNames {
            changed = ensureIconSet(catalog.appendingPathComponent("\(name).appiconset", isDirectory: true),
                                    source: source, isWatch: isWatch) || changed
        }
        return changed
    }

    private static func ensureIconSet(_ set: URL, source: URL, isWatch: Bool) -> Bool {
        let manager = FileManager.default
        var changed = false
        if !manager.fileExists(atPath: set.path) {
            guard (try? manager.createDirectory(at: set, withIntermediateDirectories: true)) != nil
            else { return false }
            changed = true
        }
        let entries = (try? manager.contentsOfDirectory(
            at: set, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let images = entries.filter {
            ["png", "jpg", "jpeg", "pdf", "heic"].contains($0.pathExtension.lowercased())
                && ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let contentsURL = set.appendingPathComponent("Contents.json")
        let named = declaredFilenames(in: contentsURL)
        // Already usable — an image is there and Contents.json names a present file (or names none
        // because there is no Contents.json to contradict it). Never overwrite someone's icon,
        // except to normalize material that breaks Apple's icon specification (see above).
        if !images.isEmpty, named.contains(where: { name in
            images.contains { $0.lastPathComponent == name }
        }) || !manager.fileExists(atPath: contentsURL.path) {
            let present = images.first { named.contains($0.lastPathComponent) } ?? images.first
            if let present {
                changed = normalizeInPlace(present) || changed
            }
            return changed
        }
        let platform = isWatch ? "watchos" : "ios"
        if let existing = images.first(where: { $0.lastPathComponent == "AppIcon.png" }) ?? images.first {
            // An image is present but Contents.json does not name a present file (the scaffold's
            // filename-less entry): point Contents.json at the image that is actually there.
            changed = normalizeInPlace(existing) || changed
            changed = write(iconSetContents(filename: existing.lastPathComponent, platform: platform),
                            to: contentsURL) || changed
            return changed
        }
        // No image at all: copy the designated one in, and make Contents.json name it (keeping an
        // existing Contents.json that already does, as Personal Memory's did).
        let destination = set.appendingPathComponent("AppIcon.png")
        if manager.fileExists(atPath: destination.path) {
            // Only a zero-byte placeholder can be here (a real image returned above).
            try? manager.removeItem(at: destination)
        }
        if source.standardizedFileURL != destination.standardizedFileURL {
            // Copy the designated image in, normalized to Apple's specification when it needs it
            // (a compliant image is copied byte for byte; an undecodable one is copied as before
            // and left for the guard/build to judge).
            if let normalized = normalizedIconPNG(from: source) {
                changed = (try? normalized.write(to: destination, options: .atomic)) != nil || changed
            } else if (try? manager.copyItem(at: source, to: destination)) != nil {
                changed = true
            }
        }
        if !named.contains("AppIcon.png") {
            changed = write(iconSetContents(filename: "AppIcon.png", platform: platform),
                            to: contentsURL) || changed
        }
        return changed
    }

    // MARK: - Icon material specification

    /// Rewrites `url` in place when its material breaks Apple's icon specification, returning
    /// whether it changed. A compliant icon, and one that cannot be decoded, are left exactly as
    /// they are.
    private static func normalizeInPlace(_ url: URL) -> Bool {
        guard let normalized = normalizedIconPNG(from: url) else { return false }
        return (try? normalized.write(to: url, options: .atomic)) != nil
    }

    /// The normalized 1024×1024 opaque full-bleed PNG for the image at `url`, or nil when the
    /// image already complies (1024×1024, square, no transparent or semi-transparent pixel) or
    /// cannot be decoded.
    static func normalizedIconPNG(from url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let analysis = analyze(image) else { return nil }
        if image.width == 1024, image.height == 1024, analysis.minAlpha > 250,
           [.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo) {
            return nil
        }
        return fullBleedIconPNG(from: image, opaqueBounds: analysis.bounds)
    }

    /// Draws `image` as a 1024×1024 opaque full-bleed icon: any transparent border is cropped
    /// away first, the centre square is taken, and the corners are filled from an enlarged copy
    /// of the picture itself — never white, never a baked-in rounded corner; iOS masks the corners.
    static func fullBleedIconPNG(from image: CGImage) -> Data? {
        guard let analysis = analyze(image) else { return nil }
        return fullBleedIconPNG(from: image, opaqueBounds: analysis.bounds)
    }

    private static func fullBleedIconPNG(from image: CGImage, opaqueBounds: CGRect?) -> Data? {
        var picture = image
        if let bounds = opaqueBounds,
           bounds != CGRect(x: 0, y: 0, width: image.width, height: image.height),
           let cropped = image.cropping(to: bounds) {
            picture = cropped
        }
        let side = min(picture.width, picture.height)
        guard side > 0,
              let square = picture.cropping(to: CGRect(x: (picture.width - side) / 2,
                                                        y: (picture.height - side) / 2,
                                                        width: side, height: side)),
              let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        // Background pass, enlarged so any transparent rounded corner of the material is pushed
        // outside the canvas and the picture's own edge colours fill the corners.
        let backgroundSide = 1024.0 * 1.25
        let backgroundOrigin = (1024.0 - backgroundSide) / 2
        context.draw(square, in: CGRect(x: backgroundOrigin, y: backgroundOrigin,
                                        width: backgroundSide, height: backgroundSide))
        context.draw(square, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        guard let icon = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, icon, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// The least alpha in the image and the bounding box of its non-transparent pixels, in image
    /// coordinates (origin top-left). Analysis renders at most 2048px on a side; the box is
    /// scaled back, so a huge source costs no huge bitmap.
    private static func analyze(_ image: CGImage) -> (minAlpha: UInt8, bounds: CGRect?)? {
        let scale = min(1.0, 2048.0 / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var minAlpha: UInt8 = 255
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width * 4
            for x in 0..<width {
                let alpha = pixels[row + x * 4 + 3]
                if alpha < minAlpha { minAlpha = alpha }
                if alpha > 8 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= 0 else { return (minAlpha, nil) }
        let inverse = 1.0 / scale
        let bounds = CGRect(x: Double(minX) * inverse, y: Double(minY) * inverse,
                            width: Double(maxX - minX + 1) * inverse,
                            height: Double(maxY - minY + 1) * inverse)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (minAlpha, bounds.isNull ? nil : bounds)
    }

    private static func declaredFilenames(in contentsURL: URL) -> [String] {
        guard let data = try? Data(contentsOf: contentsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let declared = json["images"] as? [[String: Any]] else { return [] }
        return declared.compactMap { $0["filename"] as? String }.filter { !$0.isEmpty }
    }

    private static func iconSetContents(filename: String, platform: String) -> String {
        """
        {
          "images" : [
            {
              "filename" : "\(filename)",
              "idiom" : "universal",
              "platform" : "\(platform)",
              "size" : "1024x1024"
            }
          ],
          "info" : {
            "author" : "xcode",
            "version" : 1
          }
        }

        """
    }

    private static func write(_ text: String, to url: URL) -> Bool {
        (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
    }

    // MARK: - project.pbxproj setting

    /// The project text with ASSETCATALOG_COMPILER_APPICON_NAME inserted into every app target's
    /// build-settings block that lacks a non-empty one, or nil when nothing may or need change
    /// (idempotent; a name already chosen anywhere in a block is left alone).
    static func transformedProjectText(_ text: String, iconName: String) -> String? {
        transformedProjectText(text, project: ProjectFile(text: text), iconName: iconName)
    }

    private static func transformedProjectText(_ text: String, project: ProjectFile,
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
