import Foundation
import HarnessCore

/// Runs Rem5StorageWatch shortly after launch and then every hour, in the background (2026-12-16). The prompt cache
/// can grow by gigabytes within a day of model use, so this checks more often than the developer-data sweep. What
/// it deleted — and a sweep that could not get free space back over the trigger — is appended to storage-watch.log
/// in Harness's Application Support folder; a sweep that found enough free space logs nothing.
enum StorageWatcher {
    static var log: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harness/storage-watch.log")
    }

    static func start() {
        Task.detached(priority: .background) {
            while !Task.isCancelled {
                // Soon after launch (a full disk should not wait), then hourly.
                try? await Task.sleep(for: .seconds(10))
                sweepOnce()
                try? await Task.sleep(for: .seconds(3_600 - 10))
            }
        }
    }

    static func sweepOnce() {
        let report = Rem5StorageWatch().sweep()
        guard !report.deleted.isEmpty || report.stillBelowTrigger else { return }
        func gib(_ bytes: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        var line = "\(Date().formatted(.iso8601)) 空き \(gib(report.freeBefore))・rem5キャッシュ \(gib(report.cacheBytesBefore))"
        if report.deleted.isEmpty {
            line += "：消せるキャッシュが無く、空きは基準未満のまま\n"
        } else {
            line += "：\(report.deleted.count) 件・\(gib(report.bytesFreed)) を削除"
            if report.stillBelowTrigger { line += "（空きはまだ基準未満）" }
            line += ": " + report.deleted.joined(separator: ", ") + "\n"
        }
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: log) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else {
            try? line.write(to: log, atomically: true, encoding: .utf8)
        }
    }
}
