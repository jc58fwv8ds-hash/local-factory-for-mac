import Foundation

/// Keeps the Mac's disk from filling up with rem5's regenerable caches (2026-12-16: the prompt cache had grown to
/// 47 GB and free space was down to 14 GiB; it was cleared by hand and the user asked Factory to watch it itself).
///
/// What it touches, and only that — an allowlist of two cache folders under `~/Library/Caches`:
/// - `rem5-qwen/pcache/*.r5pc`: rem5's on-disk prompt cache (serve.sh caps it at 32 GiB). Deleting an entry only
///   costs re-reading that prompt next time.
/// - `rem5/ane/*`: compiled ANE programs; they are recompiled on demand.
/// Models, projects and every other file are never touched. Symlinked cache folders or entries are skipped rather
/// than followed, and the cache folders themselves are never removed.
///
/// When free space falls below the trigger (30 GiB), the oldest entries go first until free space would be back at
/// the target (40 GiB) or nothing eligible is left. Entries touched in the last hour are kept — the server may be
/// writing or about to reuse them — unless free space is critical (under 10 GiB), when only the last ten minutes
/// are protected. Deletion is outright, not via the Trash: these are caches, and the Trash would not free the space.
public struct Rem5StorageWatch: Sendable {
    public struct Report: Equatable, Sendable {
        public var freeBefore: Int64 = 0
        public var cacheBytesBefore: Int64 = 0
        public var deleted: [String] = []
        public var bytesFreed: Int64 = 0
        /// Free space is still under the trigger after the sweep (nothing eligible was left to delete).
        public var stillBelowTrigger: Bool = false
    }

    let home: URL
    let now: Date
    let triggerBytes: Int64
    let targetBytes: Int64
    let criticalBytes: Int64
    let freeSpace: @Sendable () -> Int64?

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                now: Date = Date(),
                triggerBytes: Int64 = 30 << 30,
                targetBytes: Int64 = 40 << 30,
                criticalBytes: Int64 = 10 << 30,
                freeSpace: (@Sendable () -> Int64?)? = nil) {
        self.home = home
        self.now = now
        self.triggerBytes = triggerBytes
        self.targetBytes = targetBytes
        self.criticalBytes = criticalBytes
        self.freeSpace = freeSpace ?? { Self.freeSpace(onVolumeOf: home) }
    }

    /// The two allowlisted cache folders, relative to the home folder.
    static let cacheFolders = ["Library/Caches/rem5-qwen/pcache", "Library/Caches/rem5/ane"]

    public func sweep() -> Report {
        var report = Report()
        guard let free = freeSpace() else { return report }
        report.freeBefore = free
        let entries = cacheEntries()
        report.cacheBytesBefore = entries.reduce(0) { $0 + $1.size }
        guard free < triggerBytes else { return report }

        let protection: TimeInterval = free < criticalBytes ? 600 : 3_600
        let needed = targetBytes - free
        for entry in entries.sorted(by: { $0.modified < $1.modified }) {
            guard report.bytesFreed < needed else { break }
            guard now.timeIntervalSince(entry.modified) > protection else { continue }
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                report.deleted.append(entry.url.path)
                report.bytesFreed += entry.size
            }
        }
        report.stillBelowTrigger = free + report.bytesFreed < triggerBytes
        return report
    }

    struct Entry {
        let url: URL
        let size: Int64
        let modified: Date
    }

    /// Every deletable cache entry. The prompt cache counts only its `.r5pc` files; anything else in either folder
    /// (and any symlink, folder or entry) is left alone.
    func cacheEntries() -> [Entry] {
        var entries: [Entry] = []
        for relative in Self.cacheFolders {
            let folder = home.appendingPathComponent(relative)
            guard !isSymlink(folder),
                  let children = try? FileManager.default.contentsOfDirectory(
                      at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                                                               .contentModificationDateKey, .totalFileAllocatedSizeKey])
            else { continue }
            let promptCache = relative.hasSuffix("pcache")
            for child in children where !child.lastPathComponent.hasPrefix(".") {
                guard !isSymlink(child) else { continue }
                let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey,
                                                                 .totalFileAllocatedSizeKey])
                if promptCache {
                    guard values?.isRegularFile == true, child.pathExtension == "r5pc" else { continue }
                }
                let size = values?.isRegularFile == true
                    ? Int64(values?.totalFileAllocatedSize ?? 0)
                    : DeveloperDataJanitor.size(of: child)
                let modified = promptCache
                    ? (values?.contentModificationDate ?? .distantPast)
                    : DeveloperDataJanitor.lastUsed(child)
                entries.append(Entry(url: child, size: size, modified: modified))
            }
        }
        return entries
    }

    private func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    static func freeSpace(onVolumeOf url: URL) -> Int64? {
        guard let capacity = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        else { return nil }
        return Int64(capacity)
    }
}
