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
}
