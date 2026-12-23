import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-16: an icon-less app must never be installed (let alone repeatedly), a Watch companion that cannot be
/// reached must be reported split from the iPhone result, and 「おまかせ」 requests must be consumed by the store
/// even when no inspector view is mounted.
struct AppInstallGuardTests {
    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("install-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func projectIconChecksNameWhatIsMissing() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: nil)
            == .missingAppIconNameSetting)
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon")
            == .missingAssetCatalog)

        try write(#"{"info":{"author":"xcode","version":1}}"#,
                  to: root.appendingPathComponent("App/Assets.xcassets/Contents.json"))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon")
            == .missingIconSet("AppIcon"))

        // The scaffold's empty set: catalog and setting exist, but no image — still icon-less.
        try write(#"{"images":[{"idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/Contents.json"))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon")
            == .emptyIconSet("AppIcon"))

        try write("png-bytes",
                  to: root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"))
        // Named in Contents.json and present: passes. (The empty Contents.json above names no file, so add one.)
        try write(#"{"images":[{"filename":"AppIcon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/Contents.json"))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon") == nil)
    }

    @Test func builtAppIconChecks() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Memory.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)

        func writeInfo(_ values: [String: Any], in bundle: URL) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
            try data.write(to: bundle.appendingPathComponent("Info.plist"))
        }

        try writeInfo(["CFBundleIdentifier": "local.harness.memory"], in: app)
        #expect(AppIconInstallGuard.builtAppProblem(appURL: app, appIconName: "AppIcon")
            == .builtAppMissingIcon("Memory.app"))

        try Data("catalog AppIcon60x60@2x rendition".utf8)
            .write(to: app.appendingPathComponent("Assets.car"))
        #expect(AppIconInstallGuard.builtAppProblem(appURL: app, appIconName: "AppIcon") == nil)

        // An embedded Watch app without its own icon blocks the install too.
        let watch = app.appendingPathComponent("Watch/Memory Watch App.app", isDirectory: true)
        try FileManager.default.createDirectory(at: watch, withIntermediateDirectories: true)
        try writeInfo(["CFBundleIdentifier": "local.harness.memory.watchkitapp"], in: watch)
        #expect(AppIconInstallGuard.builtAppProblem(appURL: app, appIconName: "AppIcon")?.message
            .contains("Watch") == true)

        try writeInfo([
            "CFBundleIdentifier": "local.harness.memory.watchkitapp",
            "CFBundleIcons": ["CFBundlePrimaryIcon": ["CFBundleIconName": "AppIcon"]]
        ], in: watch)
        #expect(AppIconInstallGuard.builtAppProblem(appURL: app, appIconName: "AppIcon") == nil)
    }

    @Test func sameIconFailureStopsAfterThree() {
        let budget = InstallFailureBudget()
        let problem = AppIconProblem.missingAssetCatalog
        #expect(budget.recordIconFailure(appKey: "/p", deviceIdentifier: "D1", problem: problem).attempts == 1)
        #expect(budget.recordIconFailure(appKey: "/p", deviceIdentifier: "D1", problem: problem).attempts == 2)
        let third = budget.recordIconFailure(appKey: "/p", deviceIdentifier: "D1", problem: problem)
        #expect(third.attempts == 3 && !third.alreadyStopped)
        let fourth = budget.recordIconFailure(appKey: "/p", deviceIdentifier: "D1", problem: problem)
        #expect(fourth.attempts == 3 && fourth.alreadyStopped)
        // The error says it stopped; a success clears the budget.
        #expect(AppleAppLibraryError.iconMissing(problem, attempts: 3, alreadyStopped: false)
            .localizedDescription.contains("アイコンアセットが無い"))
        #expect(AppleAppLibraryError.iconMissing(problem, attempts: 3, alreadyStopped: false)
            .localizedDescription.contains("3回"))
        budget.recordSuccess(keyPrefix: InstallFailureBudget.keyPrefix(appKey: "/p", deviceIdentifier: "D1"))
        #expect(budget.recordIconFailure(appKey: "/p", deviceIdentifier: "D1", problem: problem).attempts == 1)
    }

    @Test func watchReachabilityIsReportedNotIgnored() {
        let phone = PhysicalAppleDevice(
            id: "11111111-1111-1111-1111-111111111111", name: "iPhone", modelName: "iPhone",
            osVersion: "27.0", connection: .wired, isPaired: true,
            isDeveloperModeEnabled: true, isBooted: true, reachability: .available)
        let watch = PhysicalAppleDevice(
            id: "22222222-2222-2222-2222-222222222222", platform: .appleWatch, name: "Apple Watch",
            modelName: "Apple Watch Series 12", osVersion: "27.0", connection: .unknown,
            isPaired: true, isDeveloperModeEnabled: true, isBooted: false,
            reachability: .unavailable, reachabilityDetail: "unavailable、最終接続 2026-11-27")

        #expect(WatchInstallReachability.problem(hasWatchCompanion: false, devices: [phone, watch]) == nil)
        let problem = WatchInstallReachability.problem(hasWatchCompanion: true, devices: [phone, watch])
        #expect(problem?.contains("unavailable") == true)
        #expect(problem?.contains("2026-11-27") == true)
        #expect(WatchInstallReachability.problem(hasWatchCompanion: true, devices: [phone])?
            .contains("見つかりません") == true)

        let reachableWatch = PhysicalAppleDevice(
            id: watch.id, platform: .appleWatch, name: watch.name, modelName: watch.modelName,
            osVersion: watch.osVersion, connection: .wireless, isPaired: true,
            isDeveloperModeEnabled: true, isBooted: true, reachability: .available)
        #expect(WatchInstallReachability.problem(hasWatchCompanion: true, devices: [phone, reachableWatch]) == nil)
        #expect(WatchInstallReachability.splitMessage(phoneDone: "入れました", watchProblem: problem)
            .hasPrefix("iPhone完了・ウォッチ未達"))
    }

    @Test func parserReadsUnavailableWatch() {
        let data = Data("""
        {"result":{"devices":[{
          "identifier":"22222222-2222-2222-2222-222222222222",
          "connectionProperties":{"pairingState":"paired","tunnelState":"disconnected",
            "lastConnectionDate":"2026-11-27T10:00:00Z"},
          "deviceProperties":{"bootState":"shutdown","developerModeStatus":"enabled",
            "name":"Apple Watch","osVersionNumber":"27.0"},
          "hardwareProperties":{"deviceType":"AppleWatch","marketingName":"Apple Watch Series 12",
            "platform":"watchOS","reality":"physical","udid":"22222222-2222-2222-2222-222222222222"}
        }]}}
        """.utf8)
        let devices = PhysicalDeviceParser.devices(from: data)
        #expect(devices.first?.platform == .appleWatch)
        #expect(devices.first?.reachability == .unavailable)
        #expect(devices.first?.reachabilityDetail?.contains("2026-11-27") == true)
    }
}

@MainActor
struct WatchInstallSessionTests {
    final class Box: @unchecked Sendable {
        var platforms: [AppleAppPlatform] = []
    }

    struct Library: AppleAppLibraryProviding {
        let app: InstallableAppleApp
        let devices: [PhysicalAppleDevice]
        let box: Box
        var watchInstallFails = false

        func discoverApps(in sources: [AppleAppSource]) async throws -> [InstallableAppleApp] { [app] }
        func listDevices() async throws -> [PhysicalAppleDevice] { devices }
        func install(_ app: InstallableAppleApp, on device: PhysicalAppleDevice,
                     onStage: @escaping @Sendable (AppleAppInstallStage) async -> Void) async throws -> AppleAppInstallReport {
            box.platforms.append(device.platform)
            if device.platform == .appleWatch, watchInstallFails {
                throw AppleAppLibraryError.installFailed(.appleWatch, reason: "devicectlでunavailableです")
            }
            return AppleAppInstallReport(
                appName: app.displayName, deviceName: device.name, platform: device.platform,
                deviceIdentifier: device.deviceIdentifier,
                watchProblem: device.platform == .iPhone
                    ? "Apple Watchはdevicectlでunavailableのため届きません(unavailable、最終接続 2026-11-27)。"
                    : nil)
        }
    }

    private func makeApp() -> InstallableAppleApp {
        InstallableAppleApp(
            id: "memory",
            source: AppleAppSource(projectID: UUID(), projectName: "Memory", rootPath: "/tmp/memory"),
            container: .init(kind: .project, relativePath: "Memory.xcodeproj"),
            scheme: "Memory", displayName: "Memory",
            configurations: [
                .init(platform: .iPhone, scheme: "Memory", productName: "Memory",
                      bundleIdentifier: "local.harness.memory", signingStyle: .automatic,
                      developmentTeam: "ABCDE12345"),
                .init(platform: .appleWatch, scheme: "Memory Watch App", productName: "Memory Watch App",
                      bundleIdentifier: "local.harness.memory.watchkitapp", signingStyle: .automatic,
                      developmentTeam: "ABCDE12345", watchRelationship: .requiresCompanion)
            ])
    }

    private func device(_ platform: AppleAppPlatform, reachability: PhysicalDeviceReachability) -> PhysicalAppleDevice {
        PhysicalAppleDevice(
            id: platform == .iPhone ? "11111111-1111-1111-1111-111111111111" : "22222222-2222-2222-2222-222222222222",
            platform: platform, name: platform.displayName, modelName: platform.displayName,
            osVersion: "27.0", connection: platform == .iPhone ? .wired : .wireless,
            isPaired: true, isDeveloperModeEnabled: true, isBooted: true,
            reachability: reachability,
            reachabilityDetail: reachability == .unavailable ? "unavailable、最終接続 2026-11-27" : nil)
    }

    private func waitIdle(_ session: AppleAppLibrarySession) async {
        for _ in 0..<200 where session.isBusy { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func unavailableWatchIsSplitFromIPhoneSuccess() async {
        let box = Box()
        let app = makeApp()
        let session = AppleAppLibrarySession(
            sources: [app.source],
            provider: Library(app: app,
                              devices: [device(.iPhone, reachability: .available),
                                        device(.appleWatch, reachability: .unavailable)],
                              box: box))
        session.refresh()
        await waitIdle(session)
        session.installOnEveryDevice(app.id)
        await waitIdle(session)
        #expect(box.platforms == [.iPhone])
        #expect(session.statusMessage?.contains("iPhone完了・ウォッチ未達") == true)
        #expect(session.errorMessage?.contains("unavailable") == true)
        #expect(session.watchProblem?.contains("2026-11-27") == true)
    }

    @Test func failedWatchInstallIsSplitFromIPhoneSuccess() async {
        let box = Box()
        let app = makeApp()
        let phone = device(.iPhone, reachability: .available)
        let watch = device(.appleWatch, reachability: .available)
        let session = AppleAppLibrarySession(
            sources: [app.source],
            provider: Library(app: app, devices: [phone, watch], box: box, watchInstallFails: true))
        session.refresh()
        await waitIdle(session)
        session.selectedPlatforms = [.iPhone, .appleWatch]
        session.selectedDeviceIDs = [.iPhone: phone.id, .appleWatch: watch.id]
        #expect(session.canInstall)
        session.installSelected()
        await waitIdle(session)
        #expect(box.platforms == [.iPhone, .appleWatch])
        #expect(session.statusMessage?.contains("iPhone完了・ウォッチ未達") == true)
        #expect(session.errorMessage?.contains("unavailable") == true)
    }
}

@MainActor
@Suite(.serialized)
struct SigningRenewalGuardTests {
    final class Box: @unchecked Sendable { var installs = 0 }

    struct Library: AppleAppLibraryProviding {
        let app: InstallableAppleApp
        let device: PhysicalAppleDevice
        let box: Box
        let succeeds: Bool
        func discoverApps(in sources: [AppleAppSource]) async throws -> [InstallableAppleApp] { [app] }
        func listDevices() async throws -> [PhysicalAppleDevice] { [device] }
        func install(_ app: InstallableAppleApp, on device: PhysicalAppleDevice,
                     onStage: @escaping @Sendable (AppleAppInstallStage) async -> Void) async throws -> AppleAppInstallReport {
            box.installs += 1
            // No profile in the report: the record is not renewed, so the app stays due.
            if succeeds {
                return AppleAppInstallReport(appName: app.displayName, deviceName: device.name, platform: .iPhone,
                                             deviceIdentifier: device.deviceIdentifier)
            }
            throw AppleAppLibraryError.iconMissing(.missingAssetCatalog, attempts: 1, alreadyStopped: false)
        }
    }

    /// An app whose signature runs out within the hour, on a connected iPhone. Everything that is counted is counted under
    /// `base`: the shared limiter keeps its count in the user's own Application Support, so with it this suite passed once a
    /// day and used up the real app's attempts (2026-12-23).
    private func withDueApp(succeeds: Bool, now: Date, _ body: (WorkspaceStore, Box) async throws -> Void) async throws {
        AutopilotRequests.shared.pending = nil
        SigningRenewalState.shared.reset()
        defer {
            SigningRenewalState.shared.reset()
            AutopilotRequests.shared.pending = nil
            }
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("renewal-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let rootPath = "/tmp/memory-renewal"
        let app = InstallableAppleApp(
            id: "memory",
            source: AppleAppSource(projectID: UUID(), projectName: "Memory", rootPath: rootPath),
            container: .init(kind: .project, relativePath: "Memory.xcodeproj"),
            scheme: "Memory", displayName: "Memory",
            configurations: [.init(platform: .iPhone, scheme: "Memory", productName: "Memory",
                                   bundleIdentifier: "local.harness.memory", signingStyle: .automatic,
                                   developmentTeam: "ABCDE12345")])
        let device = PhysicalAppleDevice(
            id: "11111111-1111-1111-1111-111111111111", name: "iPhone", modelName: "iPhone",
            osVersion: "27.0", connection: .wired, isPaired: true,
            isDeveloperModeEnabled: true, isBooted: true, reachability: .available)
        let box = Box()
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        try repository.saveLibrary(ProjectLibrary(records: [
            ProjectRecord(project: .starter, sourceLocation: rootPath)]))
        let store = WorkspaceStore(
            repository: repository,
            appleAppLibraryProvider: Library(app: app, device: device, box: box, succeeds: succeeds))

        let records = DeviceInstallRecordStore(file: base.appendingPathComponent("device-installs.json"))
        records.record(DeviceInstallRecord(
            appKey: rootPath, appName: "Memory", deviceIdentifier: device.deviceIdentifier,
            deviceName: device.name,
            profile: .init(createdAt: now.addingTimeInterval(-6 * 86_400),
                           expiresAt: now.addingTimeInterval(3_600), teamName: "")))

        store.installRecords = records
        store.automaticInstalls = AutomaticInstallLimiter(folder: base)
        try await body(store, box)
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var tomorrow: Date { now.addingTimeInterval(AutomaticInstallLimiter.window + 1) }

    @Test func renewalReportsIconFailureAndStopsAfterThree() async throws {
        try await withDueApp(succeeds: false, now: now) { store, box in
            for round in 1...3 {
                await store.renewExpiringSignatures(now: now)
                #expect(box.installs == round)
                #expect(store.notice?.message.contains("アイコンアセットが無い") == true)
                #expect(store.notice?.message.contains("同じ失敗が3回続いたため") == (round == 3))
            }
            #expect(store.notice?.message.contains("「入れ直す」を押せば") == true)
            // Said once, and stopped the next day as well.
            store.notice = nil
            await store.renewExpiringSignatures(now: now)
            await store.renewExpiringSignatures(now: tomorrow)
            #expect(box.installs == 3 && store.notice == nil)
        }
    }

    /// Renewals that succeed but leave the app due stop after three, say so once, and do not go on by themselves.
    @Test func succeedingRenewalsThatLeaveTheAppDueStopForGood() async throws {
        try await withDueApp(succeeds: true, now: now) { store, box in
            for _ in 0..<3 { await store.renewExpiringSignatures(now: now) }
            #expect(box.installs == 3)
            #expect(store.notice?.message.contains("自動で入れ直しました") == true)
            await store.renewExpiringSignatures(now: now)
            #expect(box.installs == 3)
            #expect(store.notice?.message.contains("上限（3回）") == true)
            store.notice = nil
            await store.renewExpiringSignatures(now: now)
            await store.renewExpiringSignatures(now: tomorrow)
            #expect(box.installs == 3 && store.notice == nil)
        }
    }

    /// A restart forgets what was told, not what was counted; the launch says which apps wait for the person. An install by
    /// hand brings a new signature, and that one is renewed automatically again.
    @Test func aRestartStaysStoppedUntilAnInstallByHand() async throws {
        try await withDueApp(succeeds: true, now: now) { store, box in
            store.announceExpiringSignatures(now: now)
            #expect(store.notice?.message.contains("自動で入れ直します") == true && box.installs == 0)
            for _ in 0..<3 { await store.renewExpiringSignatures(now: now) }

            SigningRenewalState.shared.reset()
            store.automaticInstalls = AutomaticInstallLimiter(folder: store.installRecords.file.deletingLastPathComponent())
            store.announceExpiringSignatures(now: now)
            let told = store.notice?.message ?? ""
            #expect(told.contains("Memory") && told.contains("上限（3回）") && told.contains("「入れ直す」を押せば") && !told.contains("自動で入れ直します"))
            store.notice = nil
            await store.renewExpiringSignatures(now: now)
            #expect(box.installs == 3 && store.notice == nil)   // told at this launch already

            let old = try #require(store.installRecords.load().first)
            let week = now.addingTimeInterval(7 * 86_400)
            store.installRecords.record(DeviceInstallRecord(appKey: old.appKey, appName: old.appName, deviceIdentifier: old.deviceIdentifier,
                                                            deviceName: old.deviceName, profile: .init(createdAt: now, expiresAt: week, teamName: "")))
            await store.renewExpiringSignatures(now: now)
            #expect(box.installs == 3)   // not due
            await store.renewExpiringSignatures(now: week.addingTimeInterval(-3_600))
            #expect(box.installs == 4)
        }
    }
}

@MainActor
@Suite(.serialized)
struct AutopilotConsumptionTests {
    @Test func pendingIsConsumedWithoutAnyView() throws {
        AutopilotRequests.shared.pending = nil
        defer {
            AutopilotRequests.shared.pending = nil
            }
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("autopilot-consume-\(UUID().uuidString)", isDirectory: true)
        let source = base.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        // A unique id: other suites' stores share the starter project's id in this process.
        let uniqueProject = HarnessProject(
            id: UUID(), name: "Autopilot Fixture", summary: "テスト用アプリ", targets: [.iPhone],
            stage: .design, progress: 0, currentActivity: "", workItems: [], activity: [])
        let record = ProjectRecord(project: uniqueProject, sourceLocation: source.path)
        try repository.saveLibrary(ProjectLibrary(records: [record]))
        let store = WorkspaceStore(repository: repository)

        // No ActivityInspectorView (or any view) is mounted here: the store alone must start the run.
        AutopilotRequests.shared.request("記録画面を直して", projectID: record.id)
        #expect(AutopilotRequests.shared.pending == nil)
        let context = try #require(store.autopilotFileEditContext)
        #expect(context.projectID == record.id)
        #expect(context.startsAutopilotPlan)
        #expect(context.initialInstruction.contains("記録画面を直して"))

        // A second request while the run is open waits; it does not replace or double-start the run.
        AutopilotRequests.shared.request("次に一覧も直して", projectID: record.id)
        #expect(AutopilotRequests.shared.pending?.text == "次に一覧も直して")
        #expect(store.autopilotFileEditContext?.id == context.id)

        // Closing the run consumes the waiting request exactly once.
        store.autopilotFileEditContext = nil
        #expect(AutopilotRequests.shared.pending == nil)
        let next = try #require(store.autopilotFileEditContext)
        #expect(next.id != context.id)
        #expect(next.initialInstruction.contains("次に一覧も直して"))
        #expect(!store.consumePendingAutopilotRequest())

        store.autopilotFileEditContext = nil
        #expect(store.autopilotFileEditContext == nil)
    }
}

/// 2026-12-16: the deterministic icon repair. A designated AppIcon.png already in the project is put
/// into each app target's catalog (Watch included) and ASSETCATALOG_COMPILER_APPICON_NAME is written
/// where missing, so the guard passes instead of the install stopping — or worse, a blank icon
/// installing. With no image in the project nothing changes and the guard still stops the install.
struct AppIconProjectRepairerTests {
    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("icon-repair-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// A synchronized-group project like Personal Memory: iPhone app + Watch app + unit tests,
    /// no ASSETCATALOG setting anywhere unless `appIconSetting` names one for the iPhone target.
    private func makeProject(in root: URL, appIconSetting: String? = nil) throws -> URL {
        let setting = appIconSetting.map { "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = \($0);\n" } ?? ""
        let pbxproj = """
        // !$*UTF8*$!
        {
        \tobjects = {
        /* Begin PBXFileSystemSynchronizedRootGroup section */
        \t\tAA0000000000000000000001 /* Memory */ = {isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {}; explicitFolders = (); path = Memory; sourceTree = "<group>"; };
        \t\tAA0000000000000000000002 /* WatchMemory */ = {isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {}; explicitFolders = (); path = WatchMemory; sourceTree = "<group>"; };
        \t\tAA0000000000000000000003 /* SharedAudio */ = {isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {}; explicitFolders = (); path = SharedAudio; sourceTree = "<group>"; };
        \t\tAA0000000000000000000004 /* MemoryTests */ = {isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {}; explicitFolders = (); path = MemoryTests; sourceTree = "<group>"; };
        /* End PBXFileSystemSynchronizedRootGroup section */
        /* Begin PBXNativeTarget section */
        \t\tBB0000000000000000000001 /* Memory */ = {
        \t\t\tisa = PBXNativeTarget;
        \t\t\tbuildConfigurationList = CC0000000000000000000001 /* Build configuration list for PBXNativeTarget "Memory" */;
        \t\t\tfileSystemSynchronizedGroups = (
        \t\t\t\tAA0000000000000000000003 /* SharedAudio */,
        \t\t\t\tAA0000000000000000000001 /* Memory */,
        \t\t\t);
        \t\t\tname = Memory;
        \t\t\tproductName = Memory;
        \t\t\tproductType = "com.apple.product-type.application";
        \t\t};
        \t\tBB0000000000000000000002 /* WatchMemory */ = {
        \t\t\tisa = PBXNativeTarget;
        \t\t\tbuildConfigurationList = CC0000000000000000000002 /* Build configuration list for PBXNativeTarget "WatchMemory" */;
        \t\t\tfileSystemSynchronizedGroups = (
        \t\t\t\tAA0000000000000000000002 /* WatchMemory */,
        \t\t\t\tAA0000000000000000000003 /* SharedAudio */,
        \t\t\t);
        \t\t\tname = WatchMemory;
        \t\t\tproductName = WatchMemory;
        \t\t\tproductType = "com.apple.product-type.application";
        \t\t};
        \t\tBB0000000000000000000003 /* MemoryTests */ = {
        \t\t\tisa = PBXNativeTarget;
        \t\t\tbuildConfigurationList = CC0000000000000000000003 /* Build configuration list for PBXNativeTarget "MemoryTests" */;
        \t\t\tfileSystemSynchronizedGroups = (
        \t\t\t\tAA0000000000000000000004 /* MemoryTests */,
        \t\t\t);
        \t\t\tname = MemoryTests;
        \t\t\tproductName = MemoryTests;
        \t\t\tproductType = "com.apple.product-type.bundle.unit-test";
        \t\t};
        /* End PBXNativeTarget section */
        /* Begin XCBuildConfiguration section */
        \t\tDD0000000000000000000001 /* Debug */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \(setting)\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;
        \t\t\t\tTARGETED_DEVICE_FAMILY = 1;
        \t\t\t};
        \t\t\tname = Debug;
        \t\t};
        \t\tDD0000000000000000000002 /* Release */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \(setting)\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;
        \t\t\t\tTARGETED_DEVICE_FAMILY = 1;
        \t\t\t};
        \t\t\tname = Release;
        \t\t};
        \t\tDD0000000000000000000003 /* Debug */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.watchkitapp;
        \t\t\t\tSDKROOT = watchos;
        \t\t\t\tTARGETED_DEVICE_FAMILY = 4;
        \t\t\t};
        \t\t\tname = Debug;
        \t\t};
        \t\tDD0000000000000000000004 /* Release */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.watchkitapp;
        \t\t\t\tSDKROOT = watchos;
        \t\t\t\tTARGETED_DEVICE_FAMILY = 4;
        \t\t\t};
        \t\t\tname = Release;
        \t\t};
        \t\tDD0000000000000000000005 /* Debug */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.tests;
        \t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/Memory.app/Memory";
        \t\t\t};
        \t\t\tname = Debug;
        \t\t};
        \t\tDD0000000000000000000006 /* Release */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.tests;
        \t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/Memory.app/Memory";
        \t\t\t};
        \t\t\tname = Release;
        \t\t};
        /* End XCBuildConfiguration section */
        /* Begin XCConfigurationList section */
        \t\tCC0000000000000000000001 /* Build configuration list for PBXNativeTarget "Memory" */ = {
        \t\t\tisa = XCConfigurationList;
        \t\t\tbuildConfigurations = (
        \t\t\t\tDD0000000000000000000001 /* Debug */,
        \t\t\t\tDD0000000000000000000002 /* Release */,
        \t\t\t);
        \t\t\tdefaultConfigurationName = Debug;
        \t\t};
        \t\tCC0000000000000000000002 /* Build configuration list for PBXNativeTarget "WatchMemory" */ = {
        \t\t\tisa = XCConfigurationList;
        \t\t\tbuildConfigurations = (
        \t\t\t\tDD0000000000000000000003 /* Debug */,
        \t\t\t\tDD0000000000000000000004 /* Release */,
        \t\t\t);
        \t\t\tdefaultConfigurationName = Debug;
        \t\t};
        \t\tCC0000000000000000000003 /* Build configuration list for PBXNativeTarget "MemoryTests" */ = {
        \t\t\tisa = XCConfigurationList;
        \t\t\tbuildConfigurations = (
        \t\t\t\tDD0000000000000000000005 /* Debug */,
        \t\t\t\tDD0000000000000000000006 /* Release */,
        \t\t\t);
        \t\t\tdefaultConfigurationName = Debug;
        \t\t};
        /* End XCConfigurationList section */
        \t};
        }
        """
        let container = root.appendingPathComponent("Memory.xcodeproj", isDirectory: true)
        try write(pbxproj, to: container.appendingPathComponent("project.pbxproj"))
        try write("// app", to: root.appendingPathComponent("Memory/MemoryApp.swift"))
        try write("// watch", to: root.appendingPathComponent("WatchMemory/WatchApp.swift"))
        try write("// shared", to: root.appendingPathComponent("SharedAudio/Shared.swift"))
        try write("// tests", to: root.appendingPathComponent("MemoryTests/Tests.swift"))
        return container
    }

    @Test func repairFillsEmptySetCreatesWatchCatalogAndWritesSetting() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root)
        // The designated image, plus decoys: a stale build product (excluded) and a deeper copy.
        try write("designated-icon", to: root.appendingPathComponent("Support/AppIcon.png"))
        try write("stale-icon", to: root.appendingPathComponent("Builds/AppIcon.png"))
        try write("deep-icon", to: root.appendingPathComponent("Deep/Nested/AppIcon.png"))
        // The empty scaffold set, exactly as Personal Memory had it, with an unrelated file inside.
        let set = root.appendingPathComponent("Memory/Assets.xcassets/AppIcon.appiconset")
        try write(#"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: set.appendingPathComponent("Contents.json"))
        try write("// generator", to: set.appendingPathComponent("GenerateIcon.swift"))

        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: nil)
            == .missingAppIconNameSetting)
        #expect(AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: nil))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon") == nil)
        #expect(try read(set.appendingPathComponent("AppIcon.png")) == "designated-icon")
        #expect(FileManager.default.fileExists(atPath: set.appendingPathComponent("GenerateIcon.swift").path))

        // The Watch target gets its own catalog in its own folder, with a watchos icon set.
        let watchSet = root.appendingPathComponent("WatchMemory/Assets.xcassets/AppIcon.appiconset")
        #expect(try read(watchSet.appendingPathComponent("AppIcon.png")) == "designated-icon")
        #expect(try read(watchSet.appendingPathComponent("Contents.json")).contains(#""watchos""#))
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent("SharedAudio/Assets.xcassets").path))

        // Debug+Release of both app targets, and not the test target's.
        let projectFile = container.appendingPathComponent("project.pbxproj")
        let repairedText = try read(projectFile)
        #expect(repairedText.components(separatedBy: "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;").count == 5)

        // Idempotent: a second run changes nothing at all.
        #expect(!AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: "AppIcon"))
        #expect(try read(projectFile) == repairedText)
        #expect(try read(set.appendingPathComponent("AppIcon.png")) == "designated-icon")
    }

    @Test func repairNeverOverwritesAnExistingIconOrChosenName() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root, appIconSetting: "MyIcon")
        try write("designated-icon", to: root.appendingPathComponent("Support/AppIcon.png"))
        let set = root.appendingPathComponent("Memory/Assets.xcassets/MyIcon.appiconset")
        try write("original-icon", to: set.appendingPathComponent("AppIcon.png"))
        try write(#"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: set.appendingPathComponent("Contents.json"))

        _ = AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: "MyIcon")
        #expect(try read(set.appendingPathComponent("AppIcon.png")) == "original-icon")
        let text = try read(container.appendingPathComponent("project.pbxproj"))
        #expect(!text.contains("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;"))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "MyIcon") == nil)
    }

    @Test func repairCreatesCatalogWhenNoneExists() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root)
        try write("designated-icon", to: root.appendingPathComponent("Support/AppIcon.png"))

        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon")
            == .missingAssetCatalog)
        #expect(AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: nil))
        let set = root.appendingPathComponent("Memory/Assets.xcassets/AppIcon.appiconset")
        #expect(try read(set.appendingPathComponent("AppIcon.png")) == "designated-icon")
        let contents = try read(set.appendingPathComponent("Contents.json"))
        #expect(contents.contains(#""AppIcon.png""#) && contents.contains(#""ios""#)
            && contents.contains("1024x1024"))
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: "AppIcon") == nil)
    }

    @Test func repairDoesNothingWithoutADesignatedImage() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root)
        let projectFile = container.appendingPathComponent("project.pbxproj")
        let before = try read(projectFile)

        #expect(!AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: nil))
        #expect(try read(projectFile) == before)
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent("Memory/Assets.xcassets").path))
        // And the guard still stops the install, naming what is missing.
        #expect(AppIconInstallGuard.projectProblem(rootURL: root, appIconName: nil)
            == .missingAppIconNameSetting)
    }
    /// 2026-12-17: icon material must follow Apple's specification — 1024×1024, full-bleed, no
    /// transparency, no baked-in rounded corners or margin (iOS applies the mask). Material with a
    /// transparent margin and rounded corners is normalized in place; a compliant icon is untouched.
    @Test func repairNormalizesIconMaterialToAppleSpecification() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root)
        // The designated image itself carries the defect: inset, rounded, transparent margin.
        try writePNG(inset: 100, cornerRadius: 180,
                     to: root.appendingPathComponent("Support/AppIcon.png"))
        // And the iPhone set already holds a copy of the same defective material.
        let set = root.appendingPathComponent("Memory/Assets.xcassets/AppIcon.appiconset")
        try writePNG(inset: 100, cornerRadius: 180, to: set.appendingPathComponent("AppIcon.png"))
        try write(#"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: set.appendingPathComponent("Contents.json"))

        #expect(AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: nil))

        // Both the existing iPhone icon and the copied Watch icon are now opaque full-bleed
        // squares: every corner pixel is the picture's own colour, not white or transparent.
        for iconURL in [set.appendingPathComponent("AppIcon.png"),
                        root.appendingPathComponent("WatchMemory/Assets.xcassets/AppIcon.appiconset/AppIcon.png")] {
            let image = try #require(CGImageSourceCreateImageAtIndex(
                CGImageSourceCreateWithURL(iconURL as CFURL, nil)!, 0, nil))
            #expect(image.width == 1024 && image.height == 1024)
            #expect([.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo))
            #expect(cornerIsPictureColour(image))
        }

        // Idempotent: normalized material complies, so a second run changes nothing.
        let normalized = try Data(contentsOf: set.appendingPathComponent("AppIcon.png"))
        #expect(!AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: "AppIcon"))
        #expect(try Data(contentsOf: set.appendingPathComponent("AppIcon.png")) == normalized)
    }

    @Test func repairLeavesACompliantIconByteForByte() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try makeProject(in: root)
        try writePNG(inset: 0, cornerRadius: 0, to: root.appendingPathComponent("Support/AppIcon.png"))
        let set = root.appendingPathComponent("Memory/Assets.xcassets/AppIcon.appiconset")
        let iconURL = set.appendingPathComponent("AppIcon.png")
        try writePNG(inset: 0, cornerRadius: 0, to: iconURL)
        try write(#"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#,
                  to: set.appendingPathComponent("Contents.json"))
        let before = try Data(contentsOf: iconURL)

        _ = AppIconProjectRepairer.repair(rootURL: root, containerURL: container, appIconName: nil)
        #expect(try Data(contentsOf: iconURL) == before)
    }

    /// A solid blue 1024×1024 PNG, optionally inset with rounded corners over transparency —
    /// the defective material shape from 2026-12-17.
    private func writePNG(inset: CGFloat, cornerRadius: CGFloat, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: (inset == 0 ? CGImageAlphaInfo.noneSkipLast
                                                        : CGImageAlphaInfo.premultipliedLast).rawValue)!
        context.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1))
        let rect = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: cornerRadius,
                               cornerHeight: cornerRadius, transform: nil))
        context.fillPath()
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    /// The top-left corner pixel is the blue picture colour (not white, not transparent black).
    private func cornerIsPictureColour(_ image: CGImage) -> Bool {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Draw the image so its top-left corner lands on the single pixel.
        context.draw(image, in: CGRect(x: 0, y: -1023, width: 1024, height: 1024))
        let pixel = context.data!.assumingMemoryBound(to: UInt8.self)
        return pixel[3] > 250 && pixel[2] > 150 && pixel[0] < 100
    }
}
