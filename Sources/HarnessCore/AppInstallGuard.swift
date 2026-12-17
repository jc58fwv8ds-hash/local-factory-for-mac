import Foundation

/// Why an app must not be installed as-is: its icon asset is missing, so the installed app would show a blank icon
/// (2026-12-16: an outside script reinstalled an icon-less app 193 times in 11-second intervals; the Factory must
/// stop instead of repeating that). The message names exactly what is missing.
public enum AppIconProblem: Equatable, Sendable {
    case missingAppIconNameSetting
    case missingAssetCatalog
    case missingIconSet(String)
    case emptyIconSet(String)
    case builtAppMissingIcon(String)

    public var message: String {
        switch self {
        case .missingAppIconNameSetting:
            "アイコンアセットが無いためインストールしませんでした。ASSETCATALOG_COMPILER_APPICON_NAME が設定されていません。"
                + "XcodeでAppIconアセットカタログを設定してください。"
        case .missingAssetCatalog:
            "アイコンアセットが無いためインストールしませんでした。プロジェクトにAssets.xcassetsが見つかりません。"
                + "Assets.xcassetsとAppIconを追加してください。"
        case .missingIconSet(let name):
            "アイコンアセットが無いためインストールしませんでした。Assets.xcassetsに\(name).appiconsetが見つかりません。"
        case .emptyIconSet(let name):
            "アイコンアセットが無いためインストールしませんでした。\(name).appiconsetにアイコン画像が入っていません。"
                + "1024×1024のアイコン画像を追加してください。"
        case .builtAppMissingIcon(let appName):
            "アイコンアセットが無いためインストールしませんでした。ビルド成果物\(appName)にアイコン"
                + "(Assets.carのAppIcon／Info.plistのCFBundleIcons)が含まれていません。"
        }
    }
}

/// The icon checks an install must pass before anything is put on a device: the project side (asset catalog plus the
/// ASSETCATALOG_COMPILER_APPICON_NAME setting plus an actual image in the set) and the built .app side.
public enum AppIconInstallGuard {
    /// Nil when the project has an asset catalog whose named icon set holds an image.
    public static func projectProblem(rootURL: URL, appIconName: String?) -> AppIconProblem? {
        guard let name = appIconName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return .missingAppIconNameSetting
        }
        let catalogs = assetCatalogs(under: rootURL)
        guard !catalogs.isEmpty else { return .missingAssetCatalog }
        var sawEmptySet = false
        for catalog in catalogs {
            let set = catalog.appendingPathComponent("\(name).appiconset", isDirectory: true)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: set.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            if iconSetHasImage(set) { return nil }
            sawEmptySet = true
        }
        return sawEmptySet ? .emptyIconSet(name) : .missingIconSet(name)
    }

    /// Nil when the built .app carries an icon (CFBundleIcons in its Info.plist, the named icon in Assets.car, or a
    /// loose icon file), including the Watch app embedded in it when there is one.
    public static func builtAppProblem(appURL: URL, appIconName: String?) -> AppIconProblem? {
        let name = appIconName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let iconName = (name?.isEmpty == false) ? name! : "AppIcon"
        guard bundleHasIcon(appURL, iconName: iconName) else {
            return .builtAppMissingIcon(appURL.lastPathComponent)
        }
        for watchApp in embeddedWatchApps(appURL: appURL)
        where !bundleHasIcon(watchApp, iconName: iconName) && !bundleHasIcon(watchApp, iconName: "AppIcon") {
            return .builtAppMissingIcon("\(appURL.lastPathComponent)/Watch/\(watchApp.lastPathComponent)")
        }
        return nil
    }

    /// The Watch apps embedded in an iPhone .app (Watch/*.app), if any.
    public static func embeddedWatchApps(appURL: URL) -> [URL] {
        let watchDirectory = appURL.appendingPathComponent("Watch", isDirectory: true)
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: watchDirectory, includingPropertiesForKeys: nil)) ?? []
        return entries.filter { $0.pathExtension == "app" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func bundleHasIcon(_ appURL: URL, iconName: String) -> Bool {
        if infoPlistDeclaresIcon(appURL.appendingPathComponent("Info.plist")) { return true }
        let car = appURL.appendingPathComponent("Assets.car")
        if let data = try? Data(contentsOf: car, options: .mappedIfSafe), data.count <= 128_000_000,
           data.range(of: Data(iconName.utf8)) != nil {
            return true
        }
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: appURL, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return entries.contains { url in
            let file = url.lastPathComponent
            guard file.hasSuffix(".png"), file.contains(iconName) || file.hasPrefix("AppIcon") else { return false }
            return ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        }
    }

    private static func infoPlistDeclaresIcon(_ infoURL: URL) -> Bool {
        guard let data = try? Data(contentsOf: infoURL), data.count <= 1_000_000,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let values = plist as? [String: Any] else { return false }
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            guard let icons = values[key] as? [String: Any],
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] else { continue }
            if let name = primary["CFBundleIconName"] as? String, !name.isEmpty { return true }
            if let files = primary["CFBundleIconFiles"] as? [String], files.contains(where: { !$0.isEmpty }) {
                return true
            }
        }
        if let files = values["CFBundleIconFiles"] as? [String], files.contains(where: { !$0.isEmpty }) {
            return true
        }
        return false
    }

    /// Asset catalogs under the project, shallowest first (the app's catalog sits near the root; a deep
    /// depth-first walk could spend its budget in unrelated folders before reaching it).
    private static func assetCatalogs(under rootURL: URL) -> [URL] {
        var catalogs: [URL] = []
        var queue: [(url: URL, depth: Int)] = [(rootURL, 0)]
        var visited = 0
        while !queue.isEmpty, visited <= 20_000 {
            let (directory, depth) = queue.removeFirst()
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])) ?? []
            for url in entries {
                visited += 1
                let name = url.lastPathComponent
                if name == "Assets.xcassets" || name.hasSuffix(".xcassets") {
                    catalogs.append(url)
                    continue
                }
                guard depth < 6,
                      !["DerivedData", "build", ".build", "node_modules", "Pods"].contains(name),
                      !name.hasSuffix(".xcodeproj"), !name.hasSuffix(".xcworkspace"),
                      (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                else { continue }
                queue.append((url, depth + 1))
            }
        }
        return catalogs
    }

    private static func iconSetHasImage(_ set: URL) -> Bool {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: set, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let images = entries.filter {
            ["png", "jpg", "jpeg", "pdf", "heic"].contains($0.pathExtension.lowercased())
                && ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        }
        guard !images.isEmpty else { return false }
        // When Contents.json names its files, at least one named file must actually be there.
        let contents = set.appendingPathComponent("Contents.json")
        guard let data = try? Data(contentsOf: contents),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let declared = json["images"] as? [[String: Any]] else { return true }
        let named = declared.compactMap { $0["filename"] as? String }.filter { !$0.isEmpty }
        if named.isEmpty { return false }
        return named.contains { name in images.contains { $0.lastPathComponent == name } }
    }
}

/// The repair budget for installs (2026-12-16): the same failure three times in a row stops further attempts of that
/// exact failure instead of looping. A success clears the count for that app and device; fixing the cause (the icon
/// check passing again) is never blocked, because the budget is keyed by the failure itself.
public final class InstallFailureBudget: @unchecked Sendable {
    public static let shared = InstallFailureBudget()
    public static let limit = 3

    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    public init() {}

    /// Records one occurrence and returns how many times this exact failure has now happened (capped at the limit,
    /// so callers can tell the stopping failure from later suppressed ones by checking `isExhausted` first).
    @discardableResult
    public func recordFailure(key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let next = min((counts[key] ?? 0) + 1, Self.limit)
        counts[key] = next
        return next
    }

    public func failureCount(key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[key] ?? 0
    }

    /// True once the same failure has reached the limit: further automatic attempts stop here.
    public func isExhausted(key: String) -> Bool {
        failureCount(key: key) >= Self.limit
    }

    /// A successful install clears every failure count for that app on that device.
    public func recordSuccess(keyPrefix: String) {
        lock.lock()
        defer { lock.unlock() }
        counts = counts.filter { !$0.key.hasPrefix(keyPrefix) }
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        counts = [:]
    }

    /// Records an icon failure for the budget: the first `limit` occurrences count, later repeats are marked
    /// already stopped so automatic callers can stay quiet instead of reporting (or retrying) forever.
    public func recordIconFailure(appKey: String, deviceIdentifier: String,
                                  problem: AppIconProblem) -> (attempts: Int, alreadyStopped: Bool) {
        let key = Self.key(appKey: appKey, deviceIdentifier: deviceIdentifier, failure: problem.message)
        if isExhausted(key: key) { return (Self.limit, true) }
        return (recordFailure(key: key), false)
    }

    public static func key(appKey: String, deviceIdentifier: String, failure: String) -> String {
        "\(appKey)|\(deviceIdentifier)|\(failure)"
    }

    public static func keyPrefix(appKey: String, deviceIdentifier: String) -> String {
        "\(appKey)|\(deviceIdentifier)|"
    }
}

/// The attempt ceiling for *automatic* installs (2026-12-17（木）): the same-failure budget above stops a
/// failing loop, but a succeeding one had no ceiling — if the renewed profile never lands in the record,
/// the app stays "due" and is reinstalled every cycle forever (the Personal Memory script looped 209 times
/// in one evening outside Factory). Automatic attempts for one app on one device are capped at `limit`
/// per day, persisted across restarts so quitting and relaunching cannot reset the count. Manual installs
/// the person asked for are never limited by this.
public final class AutomaticInstallAttemptLimiter: @unchecked Sendable {
    public static let shared = AutomaticInstallAttemptLimiter()
    public static let limit = 3
    public static let window: TimeInterval = 24 * 60 * 60

    private let lock = NSLock()
    private let fileURL: URL
    private var attempts: [String: [TimeInterval]]

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Local Factory/automatic-install-attempts.json")
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([String: [TimeInterval]].self, from: data) {
            attempts = decoded
        } else {
            attempts = [:]
        }
    }

    /// Records one automatic attempt if the ceiling allows it. False means: stop, do not attempt again
    /// until the window passes.
    public func tryAcquire(key: String, now: Date = .now) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now.timeIntervalSince1970 - Self.window
        attempts = attempts.mapValues { $0.filter { $0 > cutoff } }.filter { !$0.value.isEmpty }
        guard (attempts[key]?.count ?? 0) < Self.limit else { save(); return false }
        attempts[key, default: []].append(now.timeIntervalSince1970)
        save()
        return true
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(attempts) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

/// Whether the Watch side of an install can be reached, said plainly instead of silently installing only the iPhone
/// side (2026-12-16: the Watch was `unavailable` in devicectl since 2026-11-27 while installs reported success).
public enum WatchInstallReachability {
    /// Nil when there is no Watch companion, or a reachable Watch is present. Otherwise why the Watch side will not
    /// arrive, for the install report.
    public static func problem(hasWatchCompanion: Bool, devices: [PhysicalAppleDevice]) -> String? {
        guard hasWatchCompanion else { return nil }
        let watches = devices.filter { $0.platform == .appleWatch }
        if watches.contains(where: { $0.reachability == .available }) { return nil }
        if let watch = watches.first {
            let detail = watch.reachabilityDetail.map { "(\($0))" } ?? ""
            if watch.reachability == .unknown {
                return "Apple Watch(\(watch.name))への到達性をdevicectlで確認できませんでした\(detail)。"
                    + "Watch側が届いたとは言えません。"
            }
            return "Apple Watch(\(watch.name))はdevicectlでunavailableのため届きません\(detail)。"
                + "iPhoneのBluetoothを一時的に切るか、iPhoneを離してWatchがWi-Fiにつながるようにしてから、もう一度入れてください。"
        }
        return "Apple Watchがdevicectlの一覧に見つかりません(unavailable／未接続のため、Watch側は届きません)。"
            + "iPhoneのBluetoothを一時的に切るか、iPhoneを離してWatchがWi-Fiにつながるようにしてから、もう一度入れてください。"
    }

    /// The split result line: never a plain success when the Watch side did not arrive.
    public static func splitMessage(phoneDone: String, watchProblem: String?) -> String {
        guard let watchProblem else { return phoneDone }
        return "iPhone完了・ウォッチ未達(\(watchProblem))"
    }
}
