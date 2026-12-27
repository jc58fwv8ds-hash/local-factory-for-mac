import Foundation

/// A free account's development profile renewed before an install (2026-11-11, the user: 「署名期限を更新するため再インストール
/// しても期限あと1日という警告が昨日パーソナルメモリーから消えなかった…無料署名とかの設定もアプリが自動で行うようにして」).
/// Xcode reuses a profile that is still valid, so an install with one day left kept that one day (Personal Memory's profiles,
/// made 11/04, ran out 11/11 00:24 after the 11/10 reinstall). Profiles for the app (and the Watch app inside it) with less
/// than `threshold` left are set aside first; -allowProvisioningUpdates then makes new seven-day ones. Since 2026-12-16
/// they are backed up instead of trashed, so a failed repair or build can put them back exactly as they were.
public enum ProvisioningProfileRenewal {
    public static let threshold: TimeInterval = 3 * 86_400

    public static var profileDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Library/Developer/Xcode/UserData/Provisioning Profiles"),
                home.appendingPathComponent("Library/MobileDevice/Provisioning Profiles")]
    }

    /// Where set-aside profiles wait until the install that replaced them has succeeded.
    public static var backupDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Harness/provisioning-profile-backups", isDirectory: true)
    }

    /// The state of the newest profile for `bundleIdentifier` (and identifiers inside it, like `.watchkitapp`).
    /// When `team` is given, only that team's profiles count: another team's profile cannot sign this install.
    public static func status(bundleIdentifier: String, team: String? = nil, now: Date = .now,
                              directories: [URL] = profileDirectories) -> ProvisioningProfileStatus {
        let matching = profiles(in: directories).filter { matches($0, bundleIdentifier: bundleIdentifier, team: team) }
        // The app's own profile decides; a Watch app's profile inside it must not mask the app's missing one.
        let own = matching.filter { $0.appIdentifier.hasSuffix("." + bundleIdentifier) }
        guard let newest = (own.isEmpty ? matching : own).max(by: { $0.expiresAt < $1.expiresAt }) else { return .missing }
        if newest.expiresAt <= now { return .expired(expiresAt: newest.expiresAt) }
        if newest.expiresAt.timeIntervalSince(now) < threshold { return .expiring(expiresAt: newest.expiresAt) }
        return .valid(expiresAt: newest.expiresAt)
    }

    /// Moves the soon-to-expire (or expired) profiles of `bundleIdentifier` into a fresh backup folder, so Xcode makes
    /// new ones instead of reusing them. The returned retirement restores them if the install then fails.
    public static func retireExpiring(bundleIdentifier: String, now: Date = .now, directories: [URL] = profileDirectories,
                                      backups: URL = backupDirectory) -> ProvisioningProfileRetirement {
        let folder = backups.appendingPathComponent(UUID().uuidString, isDirectory: true)
        var moved: [(from: URL, to: URL)] = []
        for profile in profiles(in: directories)
        where matches(profile, bundleIdentifier: bundleIdentifier, team: nil)
            && profile.expiresAt.timeIntervalSince(now) < threshold {
            let destination = folder.appendingPathComponent(profile.file.lastPathComponent)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: profile.file, to: destination)
                moved.append((from: profile.file, to: destination))
            } catch { continue }
        }
        if moved.isEmpty { try? FileManager.default.removeItem(at: folder) }
        return ProvisioningProfileRetirement(moved: moved)
    }

    /// Widened from `private` (2026-12-27, eval/realistic21-20261227): `ProvisioningProfilePreflight` in the
    /// same module needs the exact same "does this cached profile match this bundle identifier" rule a renewal
    /// check uses, so a new-vs-reused-bundle-identifier judgment never drifts from the one already proven here.
    static func matches(_ profile: Details, bundleIdentifier: String, team: String?) -> Bool {
        let identifier = profile.appIdentifier
        let bundleMatches = identifier.hasSuffix("." + bundleIdentifier)
            || identifier.contains("." + bundleIdentifier + ".")
        guard bundleMatches else { return false }
        guard let team else { return true }
        return profile.teamIdentifiers.contains(team) || identifier.hasPrefix(team + ".")
    }

    /// Widened from `private` (2026-12-27): same reason as `matches` above.
    static func profiles(in directories: [URL]) -> [Details] {
        directories.flatMap { directory -> [Details] in
            guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            else { return [] }
            return files.filter { $0.pathExtension == "mobileprovision" }.compactMap { details(of: $0) }
        }
    }

    struct Details {
        let file: URL
        let appIdentifier: String
        let teamIdentifiers: [String]
        let createdAt: Date
        let expiresAt: Date
    }

    static func details(of file: URL) -> Details? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["cms", "-D", "-i", file.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // A profile that is a bare property list (not signed) is read as it is.
        return parse(data, file: file) ?? (try? Data(contentsOf: file)).flatMap { parse($0, file: file) }
    }

    static func parse(_ plist: Data, file: URL) -> Details? {
        guard let object = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              // CreationDate read the same way ProvisioningProfileReader.parse already reads it from a built
              // app's embedded.mobileprovision (DeviceInstallRecords.swift) -- same key, same plist shape, now
              // read here too so a cached profile's registration age is available before any build is attempted.
              let created = object["CreationDate"] as? Date,
              let expires = object["ExpirationDate"] as? Date,
              let entitlements = object["Entitlements"] as? [String: Any],
              let identifier = entitlements["application-identifier"] as? String else { return nil }
        return Details(file: file, appIdentifier: identifier,
                       teamIdentifiers: object["TeamIdentifier"] as? [String] ?? [], createdAt: created, expiresAt: expires)
    }
}

/// Whether the app already has a profile this install can sign with.
public enum ProvisioningProfileStatus: Equatable, Sendable {
    case missing
    case expired(expiresAt: Date)
    /// Still usable, but inside the renewal threshold: installing now would keep the short remaining life.
    case expiring(expiresAt: Date)
    case valid(expiresAt: Date)

    public var expiresAt: Date? {
        switch self {
        case .missing: nil
        case .expired(let date), .expiring(let date), .valid(let date): date
        }
    }

    /// A profile exists and has not run out (expiring counts: it can still sign, it just should be renewed).
    public var isUsable: Bool {
        switch self {
        case .valid, .expiring: true
        case .missing, .expired: false
        }
    }
}

/// Profiles set aside before an install, put back when the repair or the build that was to replace them fails.
/// A profile Xcode already replaced (same file name back in place) is never overwritten by the older backup.
public struct ProvisioningProfileRetirement: Sendable {
    let moved: [(from: URL, to: URL)]

    public var count: Int { moved.count }

    public func restore() {
        for entry in moved where !FileManager.default.fileExists(atPath: entry.from.path) {
            try? FileManager.default.createDirectory(
                at: entry.from.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.moveItem(at: entry.to, to: entry.from)
        }
    }
}
