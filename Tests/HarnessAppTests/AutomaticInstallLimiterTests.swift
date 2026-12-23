import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// The user's decision of 2026-12-23: three automatic installs for one work, the same failure three times ends it, ten a day
/// for all apps together, and no new session gets round it.
struct AutomaticInstallLimiterTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = AutomaticInstallLimiter.window

    private func inFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("install-limit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func work(_ app: String = "/tmp/limit/A", _ request: String = "一覧から削除できるようにして") -> AutomaticInstallWork {
        AutomaticInstallWork(appPath: app, request: request)
    }

    private func record(_ app: String = "/tmp/limit/A", expires: Date) -> DeviceInstallRecord {
        DeviceInstallRecord(appKey: app, appName: "A", deviceIdentifier: "phone", deviceName: "iPhone",
                            profile: .init(createdAt: expires.addingTimeInterval(-7 * day), expiresAt: expires, teamName: ""))
    }

    // MARK: - ① Three for one work

    @Test func aWorkGetsThreeTriesAndNoneOnAnotherDay() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            for _ in 0..<3 {
                #expect(limiter.begin(work(), now: now) == nil)
                limiter.succeeded(work(), now: now)
            }
            #expect(limiter.stop(of: work(), now: now) == .tries)
            for later in [0, 1, day + 1, 8 * day] { #expect(limiter.begin(work(), now: now.addingTimeInterval(later)) == .tries) }
            // Another request, and another app, are other works.
            #expect(limiter.begin(work("/tmp/limit/A", "色を変えて"), now: now) == nil)
            #expect(limiter.begin(work("/tmp/limit/B"), now: now) == nil)
        }
    }

    // MARK: - ② The same failure three times

    @Test func theSameFailureThreeTimesInARowEndsTheWork() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            var stops: [AutomaticInstallStop?] = []
            for index in 0..<3 {
                #expect(limiter.begin(work(), now: now) == nil)
                // The failure itself is the same; the folder, the address and the time in it are not.
                stops.append(limiter.failed(work(), "署名できません /tmp/\(UUID().uuidString)/A.app 0x\(index)ff 12:0\(index):31 (code 65)", now: now))
            }
            #expect(stops == [nil, nil, .sameFailure])
            #expect(limiter.begin(work(), now: now.addingTimeInterval(2 * day)) == .sameFailure)
        }
    }

    @Test func differentFailuresAreNotOneRowButTheTriesStillEnd() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            for failure in ["code 65", "code 70"] {
                #expect(limiter.begin(work(), now: now) == nil)
                #expect(limiter.failed(work(), failure, now: now) == nil)
            }
            #expect(limiter.begin(work(), now: now) == nil)
            #expect(limiter.failed(work(), "code 65", now: now) == .tries)
        }
    }

    // MARK: - ③ Ten a day for all

    @Test func allAppsTogetherGetTenInADay() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            for index in 0..<10 { #expect(limiter.begin(work("/tmp/limit/\(index)"), now: now.addingTimeInterval(Double(index) * 60)) == nil) }
            #expect(limiter.begin(work("/tmp/limit/other"), now: now.addingTimeInterval(day - 1)) == .dailyTotal)
            #expect(limiter.stop(of: work("/tmp/limit/other"), now: now.addingTimeInterval(day - 1)) == .dailyTotal)
            // The first of the ten is a day old: one place is free, not ten. The refused try used up none of the work's own.
            let next = now.addingTimeInterval(day + 1)
            #expect(limiter.begin(work("/tmp/limit/other"), now: next) == nil)
            #expect(limiter.begin(work("/tmp/limit/other"), now: next) == .dailyTotal)
        }
    }

    /// Changing the words is a new work each time; the total is what stops that.
    @Test func rewordingEndsAtTheTotal() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            let passed = (0..<30).filter { limiter.begin(work("/tmp/limit/A", "直して その\($0)"), now: now) == nil }
            #expect(passed.count == 10)
        }
    }

    // MARK: - The same work, however it is asked for again

    @Test func theWorkIsTheAppAndTheWordsOnly() throws {
        try inFolder { folder in
            let app = folder.appendingPathComponent("App", isDirectory: true), link = folder.appendingPathComponent("link")
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
            let first = work(app.path, "iPhone の一覧を、直して。")
            for path in [app.path + "/", folder.path + "/x/../App", link.path, folder.path + "/app"] {
                #expect(work(path, "iPhone の一覧を、直して。") == first, "\(path)")
            }
            for words in ["  iPhone の一覧を直して\n", "ｉＰｈｏｎｅの一覧を、直して！", "iphoneの一覧を 直して"] { #expect(work(app.path, words) == first, "\(words)") }
            #expect(work(app.path, "iPhone の一覧を消して") != first)
            #expect(work(folder.path, "iPhone の一覧を、直して。") != first)
        }
    }

    /// A restart, and a second Factory beside this one.
    @Test func everyLimiterOnTheSameFolderCountsTogether() throws {
        try inFolder { folder in
            #expect((0..<3).allSatisfy { _ in AutomaticInstallLimiter(folder: folder).begin(work(), now: now) == nil })
            #expect(AutomaticInstallLimiter(folder: folder).begin(work(), now: now) == .tries)
        }
        try inFolder { folder in
            let passed = Counter()
            DispatchQueue.concurrentPerform(iterations: 40) { index in
                let limiter = AutomaticInstallLimiter(folder: folder)
                if limiter.begin(AutomaticInstallWork(appPath: "/tmp/limit/\(index % 8)", request: "直して"), now: now) == nil { passed.add() }
            }
            #expect(passed.value == 10)
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var value = 0
        func add() { lock.withLock { value += 1 } }
    }

    @Test func aSignatureIsAWorkOfItsOwn() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            let old = AutomaticInstallWork.renewal(of: record(expires: now))
            for _ in 0..<3 { #expect(limiter.begin(old, now: now) == nil) }
            #expect(limiter.begin(.renewal(of: record(expires: now)), now: now.addingTimeInterval(day * 3)) == .tries)
            #expect(limiter.begin(.renewal(of: record(expires: now.addingTimeInterval(7 * day))), now: now) == nil)
        }
    }

    // MARK: - What is forgotten, and when nothing can be counted

    @Test func onlyAMonthWithoutAskingForgetsAWork() throws {
        try inFolder { folder in
            let limiter = AutomaticInstallLimiter(folder: folder)
            for _ in 0..<3 { #expect(limiter.begin(work(), now: now) == nil) }
            // Asked again and again, it stays stopped for good.
            for step in 1...8 { #expect(limiter.begin(work(), now: now.addingTimeInterval(Double(step) * 20 * day)) == .tries) }
            #expect(limiter.begin(work(), now: now.addingTimeInterval((160 + 31) * day)) == nil)
        }
    }

    @Test func aTryThatCannotBeWrittenDownIsNotMade() throws {
        try inFolder { folder in
            try Data().write(to: folder.appendingPathComponent("file"))
            #expect(AutomaticInstallLimiter(folder: folder.appendingPathComponent("file/below")).begin(work(), now: now) == .notCounted)

            let closed = folder.appendingPathComponent("closed", isDirectory: true)
            #expect(AutomaticInstallLimiter(folder: closed).begin(work(), now: now) == nil)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: closed.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path) }
            #expect(AutomaticInstallLimiter(folder: closed).begin(work(), now: now) == .notCounted)
        }
    }

    @Test func countsThatCannotBeReadAreNotTakenForNone() throws {
        try inFolder { folder in
            try Data("{ broken".utf8).write(to: folder.appendingPathComponent("automatic-installs.json"))
            let limiter = AutomaticInstallLimiter(folder: folder)
            #expect(limiter.begin(work(), now: now) == .dailyTotal)
            #expect(limiter.begin(work(), now: now.addingTimeInterval(day / 2)) == .dailyTotal)
            #expect(limiter.begin(work(), now: now.addingTimeInterval(day + 1)) == nil)
        }
    }

    // MARK: - The counts kept until 2026-12-23

    @Test func theOlderCountsGoOnAndAreCountedOnce() throws {
        try inFolder { folder in
            let older = folder.appendingPathComponent("automatic-install-attempts.json")
            func write(_ tries: [String: [Date]]) throws {
                try JSONEncoder().encode(tries.mapValues { $0.map(\.timeIntervalSince1970) }).write(to: older)
            }
            let key = InstallFailureBudget.keyPrefix(appKey: "/tmp/limit/A", deviceIdentifier: "phone")
            let recent = [3, 2, 1].map { now.addingTimeInterval(-3_600 * Double($0)) }
            try write([key: recent, "gone|phone|": [now.addingTimeInterval(-day - 1)]])
            let before = try Data(contentsOf: older)
            let limiter = AutomaticInstallLimiter(folder: folder)
            let renewal = AutomaticInstallWork.renewal(of: record(expires: now))
            #expect(limiter.stop(of: renewal, now: now) == .tries)
            #expect(limiter.begin(renewal, now: now) == .tries)
            // Three of the ten are used, the one older than a day is not among them, and they are not added at every look.
            let passed = (0..<10).filter { limiter.begin(work("/tmp/limit/n\($0)"), now: now) == nil }
            #expect(passed.count == 7)
            #expect(try Data(contentsOf: older) == before)

            // An older Factory still running beside this one goes on counting there.
            let next = now.addingTimeInterval(day + 7_200)
            try write([key: recent + [next.addingTimeInterval(-60)]])
            let later = (0..<12).filter { limiter.begin(work("/tmp/limit/m\($0)"), now: next) == nil }
            #expect(later.count == 9)
        }
    }

    /// Tries counted for the last signature do not weigh on the next one.
    @Test func olderCountsOfAnotherDayAreNotCarried() throws {
        try inFolder { folder in
            let key = InstallFailureBudget.keyPrefix(appKey: "/tmp/limit/A", deviceIdentifier: "phone")
            try JSONEncoder().encode([key: Array(repeating: now.timeIntervalSince1970, count: 3)])
                .write(to: folder.appendingPathComponent("automatic-install-attempts.json"))
            let limiter = AutomaticInstallLimiter(folder: folder)
            #expect(limiter.begin(work("/tmp/limit/B"), now: now) == nil)   // taken over now, asked for by its own app only later
            #expect(limiter.begin(.renewal(of: record(expires: now.addingTimeInterval(6 * day))), now: now.addingTimeInterval(5 * day)) == nil)
        }
    }
}
