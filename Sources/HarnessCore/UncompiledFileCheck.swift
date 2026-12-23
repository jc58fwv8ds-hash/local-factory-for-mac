import Foundation

/// Swift files a run saved where the Xcode project does not take them up (2026-12-24: five files went into a folder beside the
/// app's; the app was built without them, its tests passed, and the run ended with 「できました」 with nothing changed in it).
/// A file counts as taken up when a folder that Xcode keeps in step with the disk holds it, when the project names it, or when
/// it belongs to a Swift package of its own.
public enum UncompiledFileCheck {
    public static func diagnostics(rootURL: URL, savedFiles: [String]) -> [BuildFailureDiagnostic] {
        let manager = FileManager.default, names = (try? manager.contentsOfDirectory(atPath: rootURL.path)) ?? []
        // A project made anew from a description takes up its files by that.
        guard !names.contains(where: { ["Package.swift", "project.yml", "Project.swift"].contains($0) }) else { return [] }
        let projects = names.filter { $0.hasSuffix(".xcodeproj") }.compactMap {
            try? String(contentsOf: rootURL.appendingPathComponent($0 + "/project.pbxproj"), encoding: .utf8)
        }
        guard !projects.isEmpty else { return [] }
        let folders = projects.flatMap(syncedFolders)
        return savedFiles.filter { path in
            path.hasSuffix(".swift") && manager.fileExists(atPath: rootURL.appendingPathComponent(path).path)
                && !folders.contains { ("/" + path).contains("/" + $0 + "/") }
                && !projects.contains { $0.contains((path as NSString).lastPathComponent) }
                && !isInPackage(path, rootURL: rootURL)
        }.map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0, line: nil, column: nil,
                                   message: "Xcode のどのターゲットにも入っていないフォルダにあるので、アプリには入っていません。")
        }
    }

    private static func syncedFolders(_ project: String) -> [String] {
        project.matches(of: /isa = PBXFileSystemSynchronizedRootGroup;[^}]*?\bpath = "?([^";]+)"?;/).map { String($0.1) }
    }

    private static func isInPackage(_ path: String, rootURL: URL) -> Bool {
        var folder = (path as NSString).deletingLastPathComponent
        while !folder.isEmpty {
            if FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(folder + "/Package.swift").path) { return true }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return false
    }
}
