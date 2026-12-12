import CryptoKit
import Darwin
import Foundation
import HarnessCore

/// Fingerprints local inputs, including project settings and tests. Does not read dependencies/build caches.
public enum ValidationSourceIdentity {
    /// Directories whose contents are build output or dependency caches, not source — excluded from both the file
    /// count and the size count regardless of whether they happen to be git-tracked (2026-12-09: a committed
    /// outputs/ with an .app bundle and a zip pushed a repo over the 64MB validation-source limit).
    private static let excludedDirectoryNames = Set([
        ".git", ".build", ".swiftpm", "DerivedData", "build", "node_modules", "outputs", ".DS_Store"
    ])
    static let maximumFileCount = 10_000
    static let maximumTotalBytes = 64 * 1_048_576
    static let maximumFileBytes = 16 * 1_048_576
    /// A hard safety stop on the filesystem walk itself, well above the business-rule limit above, so a
    /// pathologically large tree cannot be walked in full before any limit is enforced.
    private static let hardTraversalLimit = 50_000

    public static func digest(root: URL) async throws -> String {
        // `resolvingSymlinksInPath()` alone leaves /var/folders/... (common under a temporary directory) unresolved,
        // while FileManager's own directory enumerator returns entries under the fully resolved /private/var/...;
        // the mismatch silently truncated every relative path computed below by dropping too few characters.
        let root = realResolvedPath(root.standardizedFileURL.resolvingSymlinksInPath())
        if FileManager.default.fileExists(atPath: root.appendingPathComponent(".git").path) {
            let inventory = try await BoundedCommandRunner(timeout: .seconds(10), maximumOutputBytes: 1_048_576).run(
                executableURL: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["-C", root.path, "ls-files", "--cached", "--others", "--exclude-standard", "-t", "-z"]
            )
            guard inventory.exitCode == 0, !inventory.outputWasTruncated else {
                throw RecordedValidationError.sourceUnavailable
            }
            let paths = try Set(inventory.output.split(separator: "\0").map { entry -> String in
                // Status prefixes preserve leading filename whitespace through the text runner.
                guard ["H ", "S ", "M ", "? "].contains(where: { entry.hasPrefix($0) }) else {
                    throw RecordedValidationError.sourceUnavailable
                }
                return String(entry.dropFirst(2))
            }).filter { !isExcludedPath($0) }
            let files = try paths.map { path in
                let parts = path.split(separator: "/", omittingEmptySubsequences: false)
                guard !path.hasPrefix("/"), !parts.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }) else {
                    throw RecordedValidationError.sourceUnavailable
                }
                return root.appendingPathComponent(path)
            }
            return try digest(files: files, root: root)
        }
        return try filesystemDigest(root: root)
    }

    private static func filesystemDigest(root: URL) throws -> String {
        var traversalFailed = false
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey],
            errorHandler: { _, _ in traversalFailed = true; return false }
        ) else { throw RecordedValidationError.sourceUnavailable }
        var files: [URL] = []
        var visited = 0
        for case let file as URL in enumerator {
            try Task.checkCancellation()
            if excludedDirectoryNames.contains(file.lastPathComponent) || file.lastPathComponent.hasPrefix(".build-") {
                enumerator.skipDescendants()
                continue
            }
            visited += 1
            guard visited <= hardTraversalLimit else { throw RecordedValidationError.sourceTooLarge(detail: "") }
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true else { throw RecordedValidationError.sourceUnavailable }
            guard values.isRegularFile == true else { continue }
            files.append(file)
        }
        guard !traversalFailed else { throw RecordedValidationError.sourceUnavailable }
        return try digest(files: files, root: root)
    }

    private static func realResolvedPath(_ url: URL) -> URL {
        guard let real = realpath(url.path, nil) else { return url }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    private static func isExcludedPath(_ path: String) -> Bool {
        path.split(separator: "/").contains {
            excludedDirectoryNames.contains(String($0)) || $0.hasPrefix(".build-")
        }
    }

    private static func digest(files: [URL], root: URL) throws -> String {
        // Sizes are read first, without reading any file's content, so an over-limit tree is reported with a
        // breakdown instead of spending time hashing data that will be discarded anyway.
        var sized: [(file: URL, relativePath: String, size: Int)] = []
        for file in files {
            try Task.checkCancellation()
            guard file.resolvingSymlinksInPath().standardizedFileURL == file.standardizedFileURL else {
                throw RecordedValidationError.sourceUnavailable
            }
            let relativePath = String(file.path.dropFirst(root.path.count + 1))
            let values: URLResourceValues
            do {
                values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            } catch CocoaError.fileReadNoSuchFile {
                sized.append((file, relativePath, -1))
                continue
            }
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw RecordedValidationError.sourceUnavailable
            }
            guard let size = values.fileSize else { throw RecordedValidationError.sourceUnavailable }
            guard size <= maximumFileBytes else {
                throw RecordedValidationError.sourceTooLarge(detail: breakdown(singlePath: relativePath, bytes: size))
            }
            sized.append((file, relativePath, size))
        }

        guard sized.count <= maximumFileCount else {
            throw RecordedValidationError.sourceTooLarge(detail: breakdown(
                summary: "ファイル数が\(sized.count)件（上限\(maximumFileCount)件）です。",
                entries: sized.map { (relativePath: $0.relativePath, size: $0.size) }
            ))
        }
        let totalBytes = sized.reduce(0) { $0 + max($1.size, 0) }
        guard totalBytes <= maximumTotalBytes else {
            throw RecordedValidationError.sourceTooLarge(detail: breakdown(
                summary: "合計\(megabytes(totalBytes))MB（上限\(maximumTotalBytes / 1_048_576)MB）です。",
                entries: sized.map { (relativePath: $0.relativePath, size: $0.size) }
            ))
        }

        var entries: [(String, String)] = []
        for item in sized {
            guard item.size >= 0 else {
                entries.append((item.relativePath, "missing"))
                continue
            }
            let data = try Data(contentsOf: item.file)
            guard data.count == item.size else { throw RecordedValidationError.sourceChanged }
            entries.append((item.relativePath, hash(data)))
        }
        guard !entries.isEmpty else { throw RecordedValidationError.sourceUnavailable }
        let ordered = entries.sorted { $0.0 < $1.0 }.map { [$0.0, $0.1] }
        return hash(try JSONEncoder().encode(ordered))
    }

    private static func breakdown(singlePath path: String, bytes: Int) -> String {
        "1件のファイルが\(megabytes(bytes))MBです：\(path)"
    }

    private static func breakdown(summary: String, entries: [(relativePath: String, size: Int)]) -> String {
        let largest = entries.filter { $0.size > 0 }.sorted { $0.size > $1.size }.prefix(5)
        guard !largest.isEmpty else { return summary }
        let list = largest.map { "\($0.relativePath)（\(megabytes($0.size))MB）" }.joined(separator: "、")
        return summary + "特に大きいもの：" + list
    }

    private static func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f", Double(bytes) / 1_048_576.0)
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum RecordedValidationError: LocalizedError, Sendable {
    case sourceUnavailable
    case sourceTooLarge(detail: String)
    case sourceChanged, invalidReceipt, alreadyRunning

    public var errorDescription: String? {
        switch self {
        case .sourceUnavailable: return "検証対象を安全に読み取れませんでした。フォルダとリンクを確認してください。"
        case let .sourceTooLarge(detail):
            let base = "検証対象が記録の上限を超えています。アプリのソースフォルダを選んでください。"
            return detail.isEmpty ? base : "\(base)\(detail)"
        case .sourceChanged: return "検証中にファイルが変わったため、結果を確定していません。変更が落ち着いてから再検証してください。"
        case .invalidReceipt: return "検証の記録を確認できないため、合格として保存しませんでした。"
        case .alreadyRunning: return "このプロジェクトはすでに検証中です。"
        }
    }
}
