import Foundation
import Testing
@testable import HarnessCore

struct Rem5StorageWatchTests {
    func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rem5-watch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A cache file of `bytes` last touched `hoursOld` hours ago.
    func cacheFile(_ url: URL, bytes: Int, hoursOld: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
        let date = Date().addingTimeInterval(-hoursOld * 3_600)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func pcache(_ home: URL) -> URL { home.appendingPathComponent("Library/Caches/rem5-qwen/pcache") }
    func ane(_ home: URL) -> URL { home.appendingPathComponent("Library/Caches/rem5/ane") }

    func watch(home: URL, free: Int64) -> Rem5StorageWatch {
        // Small thresholds so the fixtures stay tiny: trigger 1_000_000, target 1_600_000, critical 200_000.
        Rem5StorageWatch(home: home, triggerBytes: 1_000_000, targetBytes: 1_600_000, criticalBytes: 200_000,
                         freeSpace: { free })
    }

    @Test func enoughFreeSpaceDeletesNothing() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(at: home) }
        try cacheFile(pcache(home).appendingPathComponent("old.r5pc"), bytes: 900_000, hoursOld: 48)
        let report = watch(home: home, free: 5_000_000).sweep()
        #expect(report.deleted.isEmpty)
        #expect(report.cacheBytesBefore >= 900_000)
        #expect(FileManager.default.fileExists(atPath: pcache(home).appendingPathComponent("old.r5pc").path))
    }

    @Test func belowTriggerDeletesOldestFirstUntilTargetAndNothingElse() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(at: home) }
        try cacheFile(pcache(home).appendingPathComponent("oldest.r5pc"), bytes: 500_000, hoursOld: 72)
        try cacheFile(pcache(home).appendingPathComponent("middle.r5pc"), bytes: 500_000, hoursOld: 48)
        try cacheFile(pcache(home).appendingPathComponent("newest.r5pc"), bytes: 500_000, hoursOld: 24)
        // Not cache entries: another extension in the prompt cache, and a model file outside the allowlist.
        try cacheFile(pcache(home).appendingPathComponent("keep.txt"), bytes: 500_000, hoursOld: 72)
        try cacheFile(home.appendingPathComponent("Models/qwen/model.gguf"), bytes: 500_000, hoursOld: 72)
        // Free 700_000 of trigger 1_000_000 / target 1_600_000: freeing the two oldest (1_000_000) is enough, the newest stays.
        let report = watch(home: home, free: 700_000).sweep()
        #expect(report.deleted.map { URL(fileURLWithPath: $0).lastPathComponent } == ["oldest.r5pc", "middle.r5pc"])
        #expect(!report.stillBelowTrigger)
        for kept in ["newest.r5pc", "keep.txt"] {
            #expect(FileManager.default.fileExists(atPath: pcache(home).appendingPathComponent(kept).path))
        }
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Models/qwen/model.gguf").path))
    }

    @Test func recentEntriesAreProtectedUnlessCritical() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(at: home) }
        try cacheFile(pcache(home).appendingPathComponent("fresh.r5pc"), bytes: 900_000, hoursOld: 0.5)
        // Below the trigger but not critical: the half-hour-old entry is kept and the shortfall is reported.
        let report = watch(home: home, free: 700_000).sweep()
        #expect(report.deleted.isEmpty)
        #expect(report.stillBelowTrigger)
        // Critical: only the last ten minutes are protected, so the same entry now goes.
        let critical = watch(home: home, free: 100_000).sweep()
        #expect(critical.deleted.count == 1)
        #expect(!FileManager.default.fileExists(atPath: pcache(home).appendingPathComponent("fresh.r5pc").path))
    }

    @Test func aneEntriesGoTooAndSymlinksAreNeverFollowed() throws {
        let home = try scratch(); defer { try? FileManager.default.removeItem(at: home) }
        let compiled = ane(home).appendingPathComponent("2048-512-abc")
        try cacheFile(compiled.appendingPathComponent("program.bin"), bytes: 900_000, hoursOld: 72)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-72 * 3_600)], ofItemAtPath: compiled.path)
        // A symlinked prompt-cache folder pointing at real data: skipped whole.
        let elsewhere = home.appendingPathComponent("elsewhere")
        try cacheFile(elsewhere.appendingPathComponent("precious.r5pc"), bytes: 900_000, hoursOld: 72)
        try FileManager.default.createDirectory(at: pcache(home).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: pcache(home), withDestinationURL: elsewhere)
        let report = watch(home: home, free: 700_000).sweep()
        #expect(report.deleted.map { URL(fileURLWithPath: $0).lastPathComponent } == ["2048-512-abc"])
        #expect(FileManager.default.fileExists(atPath: elsewhere.appendingPathComponent("precious.r5pc").path))
    }
}
