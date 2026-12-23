import Darwin
import Foundation

/// What an automatic install is for: the app it puts on a device and what was asked for. Two installs with the same app and
/// the same request are the same work, whichever chat, session, run or process they come from (2026-12-23, the user:
/// 「セッションを立て直して上限を回避できないよう」). Nothing that a new session gets anew may go into it.
public struct AutomaticInstallWork: Hashable, Sendable {
    public let app: String
    public let request: String
    /// How the tries of this app and device were counted until 2026-12-23.
    let carriedKey: String?

    public init(appPath: String, request: String) {
        self.init(appPath: appPath, request: request, carriedKey: nil)
    }

    private init(appPath: String, request: String, carriedKey: String?) {
        app = Self.appIdentity(appPath)
        self.request = Self.words(request)
        self.carriedKey = carriedKey
    }

    /// The signature that runs out is the request. A renewal that never reaches the record stays the same work and stays
    /// stopped; the next signature is another work.
    public static func renewal(of record: DeviceInstallRecord) -> AutomaticInstallWork {
        AutomaticInstallWork(
            appPath: record.appKey,
            request: "署名の更新 \(record.deviceIdentifier) \(Int(record.profile?.expiresAt.timeIntervalSince1970 ?? 0))",
            carriedKey: InstallFailureBudget.keyPrefix(appKey: record.appKey, deviceIdentifier: record.deviceIdentifier))
    }

    var key: String { app + "|" + request }

    /// The folder itself, not the way it was written: through a link, with 「..」, or in other letter cases.
    private static func appIdentity(_ path: String) -> String {
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        return (try? url.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? url.path
    }

    /// The words without what sending them again may change: spaces, line ends, punctuation, full or half width, case.
    private static func words(_ text: String) -> String {
        let left = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.controlCharacters)
        return String(String.UnicodeScalarView(
            text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars.filter { !left.contains($0) }))
    }
}

/// Why an automatic install does not go on.
public enum AutomaticInstallStop: Hashable, Sendable {
    case sameFailure, tries, dailyTotal, notCounted

    public var message: String {
        switch self {
        case .sameFailure: "同じ失敗が\(AutomaticInstallLimiter.sameFailureLimit)回続いたため、自動での入れ直しを止めました。"
        case .tries: "この作業での自動の入れ直しが上限（\(AutomaticInstallLimiter.workLimit)回）に達したため止めました。"
        case .dailyTotal: "自動での入れ直しが、すべてのアプリを合わせて1日の上限（\(AutomaticInstallLimiter.dailyLimit)回）に達したため止めました。"
            + "24時間たった分から、また自動で入れ直せます。"
        case .notCounted: "入れ直した回数を記録できないため、自動では入れ直しません。"
        }
    }
}

/// The limits of *automatic* installs (2026-12-23, the user's decision, instead of three a day for each app): one work gets
/// three tries, the same failure three times in a row ends it, and all apps together get ten tries a day. Installs the
/// person asked for by hand are never limited by this.
///
/// Every count is in one file, read and written under a lock at each try: a restart, a new chat, or another Factory running
/// beside this one finds the same counts. A try that cannot be written down is not made.
///
/// The reason for limits at all (2026-12-17（木）): a renewal that works but never reaches the record leaves the app 「due」, and
/// it is installed again every cycle (the Personal Memory script looped 209 times in one evening outside Factory).
public final class AutomaticInstallLimiter: Sendable {
    public static let shared = AutomaticInstallLimiter()
    public static let workLimit = 3
    public static let sameFailureLimit = 3
    public static let dailyLimit = 10
    public static let window: TimeInterval = 24 * 60 * 60
    /// A work is forgotten when nobody has asked for it for this long. A refused try is asking too, so a loop is never forgotten.
    public static let forgottenAfter: TimeInterval = 30 * 24 * 60 * 60

    private struct Work: Codable {
        var tries = 0
        var failure: String?
        var failuresInARow = 0
        var lastAsked: TimeInterval = 0

        var stop: AutomaticInstallStop? {
            if failuresInARow >= AutomaticInstallLimiter.sameFailureLimit { return .sameFailure }
            return tries >= AutomaticInstallLimiter.workLimit ? .tries : nil
        }
    }

    private struct Counts: Codable {
        var works: [String: Work] = [:]
        /// Every try of the last day, of any work.
        var recent: [TimeInterval] = []
        /// The last day's tries of an app and device that an older Factory counted, until the renewal they belong to asks.
        var carried: [String: [TimeInterval]] = [:]
        var carriedUntil: TimeInterval = 0
    }

    private let file: URL
    private let olderFile: URL

    /// `folder` is where the counts are; a test gives its own.
    public init(folder: URL? = nil) {
        let folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Local Factory", isDirectory: true)
        file = folder.appendingPathComponent("automatic-installs.json")
        olderFile = folder.appendingPathComponent("automatic-install-attempts.json")
    }

    /// Counts one try and lets it go on (nil), or says why it may not.
    public func begin(_ work: AutomaticInstallWork, now: Date = .now) -> AutomaticInstallStop? {
        counted(now: now) { counts in
            var asked = Self.entry(of: work, in: &counts, now: now)
            defer { counts.works[work.key] = asked }
            if let stop = asked.stop { return stop }
            guard counts.recent.count < Self.dailyLimit else { return .dailyTotal }
            asked.tries += 1
            counts.recent.append(now.timeIntervalSince1970)
            return nil
        }
    }

    /// The try failed. Not nil when the work has ended with it.
    @discardableResult
    public func failed(_ work: AutomaticInstallWork, _ failure: String, now: Date = .now) -> AutomaticInstallStop? {
        counted(now: now) { counts in
            var asked = Self.entry(of: work, in: &counts, now: now)
            let failure = Self.comparable(failure)
            asked.failuresInARow = asked.failure == failure ? asked.failuresInARow + 1 : 1
            asked.failure = failure
            counts.works[work.key] = asked
            return asked.stop
        }
    }

    /// The try worked: a failure after this one is the first of its row. The tries stay counted.
    public func succeeded(_ work: AutomaticInstallWork, now: Date = .now) {
        _ = counted(now: now) { counts in
            var asked = Self.entry(of: work, in: &counts, now: now)
            (asked.failure, asked.failuresInARow) = (nil, 0)
            counts.works[work.key] = asked
            return nil
        }
    }

    /// What a try would be told now, without asking for one.
    public func stop(of work: AutomaticInstallWork, now: Date = .now) -> AutomaticInstallStop? {
        var counts = load(now: now)
        if let stop = Self.entry(of: work, in: &counts, now: now).stop { return stop }
        return counts.recent.count < Self.dailyLimit ? nil : .dailyTotal
    }

    // MARK: - Counting

    private static func entry(of work: AutomaticInstallWork, in counts: inout Counts, now: Date) -> Work {
        var entry = counts.works[work.key] ?? Work()
        entry.tries += work.carriedKey.flatMap { counts.carried.removeValue(forKey: $0)?.count } ?? 0
        entry.lastAsked = now.timeIntervalSince1970
        return entry
    }

    /// The same failure is told with another temporary folder, device session or time each time.
    private static func comparable(_ failure: String) -> String {
        failure.replacingOccurrences(
            of: #"[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}|0x[0-9A-Fa-f]+|\d{1,2}:\d{2}(:\d{2}(\.\d+)?)?"#,
            with: "#", options: .regularExpression)
    }

    // MARK: - The file

    private func counted(now: Date, _ change: (inout Counts) -> AutomaticInstallStop?) -> AutomaticInstallStop? {
        guard let lock = lock() else { return .notCounted }
        defer { close(lock) }
        var counts = load(now: now)
        let stop = change(&counts)
        guard let data = try? JSONEncoder().encode(counts), (try? data.write(to: file, options: .atomic)) != nil else { return .notCounted }
        return stop
    }

    /// Held by one try at a time, in this process or another. Nil when it cannot be had within a second.
    private func lock() -> Int32? {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(file.path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        for _ in 0..<40 {
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return descriptor }
            usleep(25_000)
        }
        close(descriptor)
        return nil
    }

    private func load(now: Date) -> Counts {
        let now = now.timeIntervalSince1970
        var counts = Counts()
        if FileManager.default.fileExists(atPath: file.path) {
            // Counts that cannot be read are not taken for none: a day passes before the next automatic install.
            counts = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Counts.self, from: $0) }
                ?? Counts(recent: Array(repeating: now, count: Self.dailyLimit))
        }
        takeOver(into: &counts, now: now)
        counts.recent.removeAll { $0 <= now - Self.window }
        counts.carried = counts.carried.mapValues { $0.filter { $0 > now - Self.window } }.filter { !$0.value.isEmpty }
        counts.works = counts.works.filter { $0.value.lastAsked > now - Self.forgottenAfter }
        return counts
    }

    /// The tries an older Factory counted, also one still used beside this one, so that the new rule starts nobody at zero.
    private func takeOver(into counts: inout Counts, now: TimeInterval) {
        guard let data = try? Data(contentsOf: olderFile),
              let older = try? JSONDecoder().decode([String: [TimeInterval]].self, from: data) else { return }
        let since = counts.carriedUntil
        for (key, tries) in older {
            let new = tries.filter { $0 > since }
            counts.carried[key, default: []] += new
            counts.recent += new
            counts.carriedUntil = max(counts.carriedUntil, new.max() ?? 0)
        }
    }
}
