import Darwin
import Foundation

/// The OS sandbox for building and testing an Xcode project (2026-10-12 review: SwiftPM packages ran isolated, Xcode
/// projects did not). xcodebuild talks to many system services (the build service, the Simulator, the test runner), so
/// unlike the SwiftPM profile reads and service lookups stay open; what the AI-written code and its build scripts lose is
/// the network (only local sockets remain) and every write outside the run's own folder and macOS's per-user temporary and
/// cache folders. Measured on HarnessRemote (iOS app, 8 tests): build 4.3 s and tests pass inside it, a write to
/// ~/Desktop and a request to example.com are refused. Packages are fetched before, outside it (see the service).
/// HarnessRemote itself, and the live test that re-measured this against it, were removed 2026-12-26; the mechanism
/// and this measurement's conclusion still hold, just demonstrated against SwiftPM/Xcode projects in general now.
public enum XcodeIsolation {
    /// Swift macro plugins put themselves in a sandbox, which a sandboxed process may not do; the outer one stays.
    public static let buildSettings = ["OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox"]

    /// `actool` and `ibtool` hand their work to a helper (`ibtoold`) that outlives the build and serves the next one of this
    /// Mac, whoever starts it. Born in here it stays in here: for minutes afterwards every other build with an asset
    /// catalog, also one in Xcode itself, failed with 「You don’t have permission to save the file
    /// “GeneratedAssetSymbols.swift”」 (2026-12-23, measured). With this they do the work themselves and leave nobody behind.
    public static let environment = ["IBToolNeverDeque": "1"]

    public static func profile(workDirectory: URL) -> String {
        func quote(_ path: String) -> String {
            "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        // Xcode's own package graph loading caches compiled Package.swift manifests at this fixed path under the
        // real home directory (not the per-user temp/cache folders above, and not redirected by any xcodebuild
        // flag), even with -disableAutomaticPackageResolution and dependencies already cloned. Without this, the
        // first isolated build after a cold cache failed with "Operation not permitted", reported as an
        // unclassifiable code failure (2026-12-09).
        let swiftPMManifestCache = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/org.swift.swiftpm", isDirectory: true).path
        let writable = [workDirectory.path, swiftPMManifestCache]
            + [_CS_DARWIN_USER_TEMP_DIR, _CS_DARWIN_USER_CACHE_DIR].compactMap(userDirectory)
        return """
        (version 1)
        (allow default)
        (deny network*)
        (allow network* (local unix-socket))
        (deny file-write*)
        (allow file-write* \(writable.map { "(subpath \(quote(resolved($0))))" }.joined(separator: " "))
            (literal "/dev/null") (literal "/dev/ptmx") (literal "/dev/tty") (regex #"^/dev/ttys[0-9]+$"))
        """
    }

    private static func userDirectory(_ name: Int32) -> String? {
        let length = confstr(name, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        confstr(name, &buffer, length)
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return path.isEmpty ? nil : path
    }

    /// The sandbox matches real paths: /tmp and /var are links to /private/....
    /// Foundation's `resolvingSymlinksInPath` drops "/private" and leaves paths that do not exist yet alone, so the real
    /// path of the longest existing parent is taken with realpath(3) and the rest appended.
    static func resolved(_ path: String) -> String {
        var existing = URL(fileURLWithPath: path).standardizedFileURL, rest: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            rest.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        guard let real = realpath(existing.path, nil) else { return path }
        defer { free(real) }
        return rest.reduce(URL(fileURLWithPath: String(cString: real))) { $0.appendingPathComponent($1) }.path
    }
}

/// Xcode evaluates Swift package manifests inside its own sandbox. Inside Factory's isolation that nested
/// sandbox_apply is refused whenever the outer profile denies anything the inner one allows (network, writes
/// outside the run folder), so every Xcode project with a local package reference failed validation with
/// "sandbox-exec: sandbox_apply: Operation not permitted" (2026-12-12, measured). The SwiftPM path already
/// solves this with --disable-sandbox: the nested sandbox goes away, the outer one stays, and manifest code
/// still runs with no network and writes confined to the run folder. Xcode's equivalent switch is the
/// IDEPackageSupportDisableManifestSandbox default; it is turned on only while an isolated build/test runs
/// and restored afterwards, reference-counted so overlapping validations do not switch it off under each other.
public enum XcodeManifestSandbox {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var holders = 0
    private nonisolated(unsafe) static var previous: Bool?

    public static func acquire() {
        lock.lock()
        defer { lock.unlock() }
        if holders == 0 {
            previous = CFPreferencesCopyAppValue(
                "IDEPackageSupportDisableManifestSandbox" as CFString,
                "com.apple.dt.Xcode" as CFString) as? Bool
            CFPreferencesSetAppValue(
                "IDEPackageSupportDisableManifestSandbox" as CFString,
                kCFBooleanTrue,
                "com.apple.dt.Xcode" as CFString)
            CFPreferencesAppSynchronize("com.apple.dt.Xcode" as CFString)
        }
        holders += 1
    }

    public static func release() {
        lock.lock()
        defer { lock.unlock() }
        holders = max(0, holders - 1)
        guard holders == 0 else { return }
        CFPreferencesSetAppValue(
            "IDEPackageSupportDisableManifestSandbox" as CFString,
            previous.map { $0 ? kCFBooleanTrue : kCFBooleanFalse },
            "com.apple.dt.Xcode" as CFString)
        CFPreferencesAppSynchronize("com.apple.dt.Xcode" as CFString)
        previous = nil
    }
}
