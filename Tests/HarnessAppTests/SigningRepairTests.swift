import Foundation
@testable import HarnessApp
@testable import HarnessCore
import Testing

/// 2026-12-16: pressing install must finish the install, including a team that was never set and a missing,
/// expired, or expiring profile. These cover the decisions; the Xcode GUI itself is verified live by the supervisor.
struct SigningRepairTests {
    private func settingsJSON(team: String?) -> String {
        let teamLine = team.map { "\"DEVELOPMENT_TEAM\": \"\($0)\"," } ?? ""
        return """
        [{"target":"Memory","buildSettings":{"PRODUCT_NAME":"Memory",
        "PRODUCT_BUNDLE_IDENTIFIER":"local.harness.memory","CODE_SIGN_STYLE":"Automatic",\(teamLine)
        "PRODUCT_TYPE":"com.apple.product-type.application","PLATFORM_NAME":"iphoneos",
        "SUPPORTED_PLATFORMS":"iphoneos iphonesimulator","WRAPPER_EXTENSION":"app"}}]
        """
    }

    @Test func parsersKeepTheTeamValueAndTargetName() throws {
        let app = try #require(AppleAppBuildSettingsParser.configuration(
            from: settingsJSON(team: "ABCDE12345"), requestedPlatform: .iPhone, scheme: "Memory"))
        #expect(app.developmentTeam == "ABCDE12345" && app.hasDevelopmentTeam && app.targetName == "Memory")

        let project = try #require(XcodeSigningSettingsParser.configuration(
            from: settingsJSON(team: "ABCDE12345"), containerName: "Memory.xcodeproj", scheme: "Memory"))
        #expect(project.developmentTeam == "ABCDE12345" && project.targetName == "Memory")

        // A value that is not a team identifier is not a team, however it got there.
        let invalid = try #require(AppleAppBuildSettingsParser.configuration(
            from: settingsJSON(team: "PERSONALTEAM"), requestedPlatform: .iPhone, scheme: "Memory"))
        #expect(invalid.developmentTeam == nil && !invalid.hasDevelopmentTeam && invalid.targetName == "Memory")

        let unset = try #require(XcodeSigningSettingsParser.configuration(
            from: settingsJSON(team: nil), containerName: "Memory.xcodeproj", scheme: "Memory"))
        #expect(unset.developmentTeam == nil && !unset.hasDevelopmentTeam)
    }

    private var projectText: String {
        """
        /* Begin XCBuildConfiguration section */
            A1 /* Debug */ = {
                isa = XCBuildConfiguration;
                buildSettings = {
                    CODE_SIGN_STYLE = Automatic;
                    PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;
                };
                name = Debug;
            };
            A2 /* Release */ = {
                isa = XCBuildConfiguration;
                buildSettings = {
                    CODE_SIGN_STYLE = Automatic;
                    DEVELOPMENT_TEAM = "";
                    PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;
                };
                name = Release;
            };
            B1 /* Debug */ = {
                isa = XCBuildConfiguration;
                buildSettings = {
                    CODE_SIGN_STYLE = Automatic;
                    PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.watchkitapp;
                };
                name = Debug;
            };
            B2 /* Release */ = {
                isa = XCBuildConfiguration;
                buildSettings = {
                    CODE_SIGN_STYLE = Automatic;
                    PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory.watchkitapp;
                };
                name = Release;
            };
            C1 /* Debug */ = {
                isa = XCBuildConfiguration;
                buildSettings = {
                    CODE_SIGN_STYLE = Manual;
                    PROVISIONING_PROFILE_SPECIFIER = "Manual Profile";
                };
                name = Debug;
            };
        /* End XCBuildConfiguration section */
        """
    }

    @Test func writerFillsEveryAutomaticTargetAndLeavesManualAlone() throws {
        let updated = try #require(SigningTeamProjectWriter.transformedProjectText(projectText, team: "ABCDE12345"))
        #expect(updated.components(separatedBy: "DEVELOPMENT_TEAM = ABCDE12345;").count == 5)   // 4 blocks + split tail
        #expect(!updated.contains("DEVELOPMENT_TEAM = \"\";"))
        let manual = try #require(updated.range(of: "CODE_SIGN_STYLE = Manual;"))
        #expect(!updated[manual.lowerBound...].contains("DEVELOPMENT_TEAM"))
        // Idempotent: a second pass changes nothing.
        #expect(SigningTeamProjectWriter.transformedProjectText(updated, team: "ABCDE12345") == nil)
    }

    @Test func writerHandlesSingleLineBuildSettingsBlocks() throws {
        // The scaffold template writes each configuration on one line; the
        // writer must not copy the text before the anchor as "indent"
        // (2026-12-17: it duplicated "buildSettings = {" and the project
        // became unreadable, so a brand-new app could not be installed).
        let singleLine = """
        I1 /* Debug */ = {isa = XCBuildConfiguration; buildSettings = {CODE_SIGN_STYLE = Automatic; PRODUCT_NAME = App;}; name = Debug; };
        I2 /* Release */ = {isa = XCBuildConfiguration; buildSettings = {BUNDLE_LOADER = "$(TEST_HOST)"; CODE_SIGN_STYLE = Automatic; PRODUCT_NAME = AppTests;}; name = Release; };
        """
        let updated = try #require(SigningTeamProjectWriter.transformedProjectText(singleLine, team: "ABCDE12345"))
        #expect(updated.components(separatedBy: "DEVELOPMENT_TEAM = ABCDE12345;").count == 3)
        #expect(updated.components(separatedBy: "buildSettings = {").count == 3)
        #expect(SigningTeamProjectWriter.transformedProjectText(updated, team: "ABCDE12345") == nil)
    }

    @Test func writerRefusesAnotherTeamAndMissingAnchor() {
        let other = projectText.replacingOccurrences(
            of: "CODE_SIGN_STYLE = Automatic;\n            PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;",
            with: "CODE_SIGN_STYLE = Automatic;\n            DEVELOPMENT_TEAM = ZYXWV98765;\n            PRODUCT_BUNDLE_IDENTIFIER = local.harness.memory;")
        #expect(SigningTeamProjectWriter.transformedProjectText(other, team: "ABCDE12345") == nil)
        #expect(SigningTeamProjectWriter.transformedProjectText("buildSettings = { PRODUCT_NAME = App; };",
                                                               team: "ABCDE12345") == nil)
        #expect(SigningTeamProjectWriter.transformedProjectText(projectText, team: "not-a-team") == nil)
    }

    @Test func writerWritesTheProjectFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("signing-\(UUID().uuidString)")
        let project = root.appendingPathComponent("Memory.xcodeproj")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try projectText.write(to: project.appendingPathComponent("project.pbxproj"), atomically: true, encoding: .utf8)
        #expect(SigningTeamProjectWriter.write(team: "ABCDE12345", containerURL: project, rootURL: root))
        let written = try String(contentsOf: project.appendingPathComponent("project.pbxproj"), encoding: .utf8)
        #expect(written.contains("DEVELOPMENT_TEAM = ABCDE12345;"))
        #expect(!SigningTeamProjectWriter.write(team: "ABCDE12345", containerURL: project, rootURL: root))
    }

    @Test func profileStatusDistinguishesMissingExpiredExpiringAndValid() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate))
        func write(_ name: String, bundle: String, team: String, expires: Date, created: Date = Date(timeIntervalSinceReferenceDate: 0)) throws {
            let plist: [String: Any] = [
                "CreationDate": created,
                "ExpirationDate": expires,
                "TeamIdentifier": [team],
                "Entitlements": ["application-identifier": "\(team).\(bundle)"]
            ]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: directory.appendingPathComponent(name + ".mobileprovision"))
        }
        let bundle = "local.harness.memory"
        #expect(ProvisioningProfileRenewal.status(bundleIdentifier: bundle, team: "ABCDE12345",
                                                  now: now, directories: [directory]) == .missing)
        try write("expired", bundle: bundle, team: "ABCDE12345", expires: now.addingTimeInterval(-86_400))
        #expect(ProvisioningProfileRenewal.status(bundleIdentifier: bundle, team: "ABCDE12345",
                                                  now: now, directories: [directory])
            == .expired(expiresAt: now.addingTimeInterval(-86_400)))
        try write("expiring", bundle: bundle, team: "ABCDE12345", expires: now.addingTimeInterval(86_400))
        #expect(ProvisioningProfileRenewal.status(bundleIdentifier: bundle, team: "ABCDE12345",
                                                  now: now, directories: [directory])
            == .expiring(expiresAt: now.addingTimeInterval(86_400)))
        try write("valid", bundle: bundle, team: "ABCDE12345", expires: now.addingTimeInterval(6 * 86_400))
        #expect(ProvisioningProfileRenewal.status(bundleIdentifier: bundle, team: "ABCDE12345",
                                                  now: now, directories: [directory])
            == .valid(expiresAt: now.addingTimeInterval(6 * 86_400)))
        // Another team's profile does not count for this team.
        #expect(ProvisioningProfileRenewal.status(bundleIdentifier: bundle, team: "ZYXWV98765",
                                                  now: now, directories: [directory]) == .missing)
    }

    /// 2026-12-27, eval/realistic21-20261227: the preflight diagnostic's own fixture helper -- `created` is the
    /// one new thing this round (CreationDate, read the same way DeviceInstallRecords.swift's
    /// ProvisioningProfileReader.parse already reads it from a built app's embedded profile).
    private func writeProfile(_ name: String, bundle: String, team: String, created: Date, expires: Date, in directory: URL) throws {
        let plist: [String: Any] = [
            "CreationDate": created,
            "ExpirationDate": expires,
            "TeamIdentifier": [team],
            "Entitlements": ["application-identifier": "\(team).\(bundle)"]
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: directory.appendingPathComponent(name + ".mobileprovision"))
    }

    @Test func preflightCountsDistinctRecentBundleIdentifiersAcrossTheSevenDayBoundary() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate))
        let team = "ABCDE12345"

        // Nothing cached at all: a brand-new bundle identifier, zero recent creations.
        var summary = ProvisioningProfilePreflight.summary(
            bundleIdentifier: "local.harness.new1", team: team, now: now, windowDays: 7, directories: [directory])
        #expect(summary.isNewBundleIdentifier && summary.recentlyCreatedBundleIdentifierCount == 0 && summary.note == nil)

        // Just inside the 7-day window (6 days 23 hours ago): counted.
        try writeProfile("insideWindow", bundle: "local.harness.insideWindow", team: team,
                         created: now.addingTimeInterval(-(7 * 86_400 - 3_600)), expires: now.addingTimeInterval(6 * 86_400), in: directory)
        // Just outside the 7-day window (7 days 1 hour ago): not counted.
        try writeProfile("outsideWindow", bundle: "local.harness.outsideWindow", team: team,
                         created: now.addingTimeInterval(-(7 * 86_400 + 3_600)), expires: now.addingTimeInterval(6 * 86_400), in: directory)
        summary = ProvisioningProfilePreflight.summary(
            bundleIdentifier: "local.harness.new1", team: team, now: now, windowDays: 7, directories: [directory])
        #expect(summary.recentlyCreatedBundleIdentifierCount == 1)
        #expect(summary.note?.contains("1件") == true)

        // A second, distinct bundle identifier created inside the window: now 2.
        try writeProfile("anotherInsideWindow", bundle: "local.harness.anotherInsideWindow", team: team,
                         created: now.addingTimeInterval(-86_400), expires: now.addingTimeInterval(6 * 86_400), in: directory)
        summary = ProvisioningProfilePreflight.summary(
            bundleIdentifier: "local.harness.new1", team: team, now: now, windowDays: 7, directories: [directory])
        #expect(summary.recentlyCreatedBundleIdentifierCount == 2)
    }

    @Test func preflightNeverDoubleCountsARenewalOfTheSameBundleIdentifier() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate))
        let team = "ABCDE12345"

        // The same bundle identifier created 10 days ago (outside the window), then renewed yesterday (a fresh
        // CreationDate, inside the window) -- the renewal must not look like a second new bundle identifier.
        try writeProfile("original", bundle: "local.harness.renewed", team: team,
                         created: now.addingTimeInterval(-10 * 86_400), expires: now.addingTimeInterval(-3 * 86_400), in: directory)
        try writeProfile("renewed", bundle: "local.harness.renewed", team: team,
                         created: now.addingTimeInterval(-86_400), expires: now.addingTimeInterval(6 * 86_400), in: directory)
        let summary = ProvisioningProfilePreflight.summary(
            bundleIdentifier: "local.harness.renewed", team: team, now: now, windowDays: 7, directories: [directory])
        // Earliest known creation (10 days ago) is outside the window, so this identifier contributes 0 to the count.
        #expect(summary.recentlyCreatedBundleIdentifierCount == 0)
        #expect(!summary.isNewBundleIdentifier)
        #expect(summary.note == nil)
    }

    @Test func preflightTreatsAnExistingBundleIdentifierAsReuseNotNewRegardlessOfTheCount() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate))
        let team = "ABCDE12345"

        // Ten other bundle identifiers created inside the window (a high count)...
        for index in 0..<10 {
            try writeProfile("other\(index)", bundle: "local.harness.other\(index)", team: team,
                             created: now.addingTimeInterval(-Double(index) * 3_600), expires: now.addingTimeInterval(6 * 86_400), in: directory)
        }
        // ...and the bundle identifier about to be built already has its own cached profile too (a reuse).
        try writeProfile("reused", bundle: "local.harness.reused", team: team,
                         created: now.addingTimeInterval(-2 * 86_400), expires: now.addingTimeInterval(5 * 86_400), in: directory)
        let summary = ProvisioningProfilePreflight.summary(
            bundleIdentifier: "local.harness.reused", team: team, now: now, windowDays: 7, directories: [directory])
        #expect(summary.recentlyCreatedBundleIdentifierCount == 11)      // the count itself is unaffected
        #expect(!summary.isNewBundleIdentifier)                          // but this one is a reuse, not new
        #expect(summary.note == nil)                                     // so no note, despite the high count
    }

    @Test func journalLabelsCarryNoTeamOrAccount() {
        let labels = XcodeSigningRepairer.sanitizedLabels([
            "Taro Yamada (Personal Team)", "Team ABCDE12345", "taro@example.com", "Signing & Capabilities"
        ])
        #expect(labels == ["Personal Team項目", "Team 〈team〉", "〈account〉", "Signing & Capabilities"])
    }
}

/// The install order of operations, with a fake repairer: valid profiles never open Xcode, a missing one is
/// repaired exactly once, and a failed repair still returns so the caller builds once.
struct SigningPreparationTests {
    final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Value
        init(_ value: Value) { self.value = value }
        func get() -> Value { lock.withLock { value } }
        func set(_ newValue: Value) { lock.withLock { value = newValue } }
        func update(_ change: (inout Value) -> Void) { lock.withLock { change(&value) } }
    }

    struct FakeRepairer: SigningRepairing {
        let calls: Box<Int>
        let failure: SigningRepairError?
        func repairSigning(_ request: SigningRepairRequest) async throws {
            calls.update { $0 += 1 }
            if let failure { throw failure }
        }
    }

    private func preparer(
        status: Box<ProvisioningProfileStatus>,
        repairCalls: Box<Int>,
        failure: SigningRepairError? = nil,
        detected: String? = nil,
        writeSucceeds: Bool = true,
        retireCalls: Box<Int> = Box(0)
    ) -> SigningPreparer {
        SigningPreparer(
            repairer: FakeRepairer(calls: repairCalls, failure: failure),
            detectedTeam: { detected },
            profileStatus: { _, _ in status.get() },
            retireProfiles: { _ in retireCalls.update { $0 += 1 }; return ProvisioningProfileRetirement(moved: []) },
            writeTeam: { _, _, _ in writeSucceeds }
        )
    }

    private func prepare(_ preparer: SigningPreparer, currentTeam: String?,
                         reread: String? = nil) async -> SigningPreparation {
        await preparer.prepare(
            containerURL: URL(fileURLWithPath: "/tmp/Memory.xcodeproj"),
            rootURL: URL(fileURLWithPath: "/tmp"),
            targetName: "Memory",
            bundleIdentifier: "local.harness.memory",
            deviceName: "iPhone",
            platform: .iPhone,
            currentTeam: currentTeam,
            rereadTeam: { reread },
            onSigningSetup: {}
        )
    }

    @Test func validProfileBuildsWithoutRepair() async {
        let calls = Box(0), retire = Box(0)
        let status = Box(ProvisioningProfileStatus.valid(expiresAt: Date().addingTimeInterval(6 * 86_400)))
        let result = await prepare(preparer(status: status, repairCalls: calls, retireCalls: retire),
                                   currentTeam: "ABCDE12345")
        #expect(calls.get() == 0 && retire.get() == 0 && !result.repairAttempted && result.repairProblem == nil)
    }

    @Test func missingProfileIsRepairedExactlyOnce() async {
        let calls = Box(0)
        let status = Box(ProvisioningProfileStatus.missing)
        // The repair creates the profile: the status the verification reads afterwards is valid.
        let repairer = SigningPreparer(
            repairer: FakeRepairer(calls: calls, failure: nil),
            detectedTeam: { nil },
            profileStatus: { _, _ in
                calls.get() == 0 ? .missing : .valid(expiresAt: Date().addingTimeInterval(7 * 86_400))
            },
            retireProfiles: { _ in ProvisioningProfileRetirement(moved: []) },
            writeTeam: { _, _, _ in true }
        )
        _ = status
        let result = await prepare(repairer, currentTeam: "ABCDE12345")
        #expect(calls.get() == 1 && result.repairAttempted && result.repairProblem == nil && result.retirement == nil)
    }

    @Test func failedRepairStillReturnsForTheOneBuild() async {
        let calls = Box(0)
        let status = Box(ProvisioningProfileStatus.expired(expiresAt: Date().addingTimeInterval(-86_400)))
        let result = await prepare(
            preparer(status: status, repairCalls: calls, failure: .signInRequired),
            currentTeam: "ABCDE12345")
        #expect(calls.get() == 1 && result.repairAttempted)
        #expect(result.repairProblem?.contains("サインイン") == true)
        #expect(result.retirement != nil)   // set-aside profiles go back if the build then fails
    }

    @Test func detectedTeamIsWrittenAndReread() async {
        let calls = Box(0)
        let status = Box(ProvisioningProfileStatus.valid(expiresAt: Date().addingTimeInterval(6 * 86_400)))
        let result = await prepare(
            preparer(status: status, repairCalls: calls, detected: "ABCDE12345"),
            currentTeam: nil, reread: "ABCDE12345")
        #expect(result.teamForBuild == nil && calls.get() == 0)
    }

    @Test func unwritableProjectFallsBackToTheCommandLineTeam() async {
        let calls = Box(0)
        let status = Box(ProvisioningProfileStatus.valid(expiresAt: Date().addingTimeInterval(6 * 86_400)))
        let result = await prepare(
            preparer(status: status, repairCalls: calls, detected: "ABCDE12345", writeSucceeds: false),
            currentTeam: nil, reread: nil)
        #expect(result.teamForBuild == "ABCDE12345" && calls.get() == 0)
    }

    @Test func unverifiedRepairReportsTheProblem() async {
        let calls = Box(0)
        let expiry = Date().addingTimeInterval(86_400)
        let status = Box(ProvisioningProfileStatus.expiring(expiresAt: expiry))
        let result = await prepare(preparer(status: status, repairCalls: calls), currentTeam: "ABCDE12345")
        #expect(calls.get() == 1 && result.repairProblem != nil && result.retirement != nil)
    }
}

@MainActor
struct SigningInstallGateTests {
    struct Library: AppleAppLibraryProviding {
        let app: InstallableAppleApp
        let device: PhysicalAppleDevice
        func discoverApps(in sources: [AppleAppSource]) async throws -> [InstallableAppleApp] { [app] }
        func listDevices() async throws -> [PhysicalAppleDevice] { [device] }
        func install(_ app: InstallableAppleApp, on device: PhysicalAppleDevice,
                     onStage: @escaping @Sendable (AppleAppInstallStage) async -> Void) async throws -> AppleAppInstallReport {
            AppleAppInstallReport(appName: app.displayName, deviceName: device.name, platform: device.platform)
        }
    }

    private func session(signingStyle: XcodeSigningStyle) async -> AppleAppLibrarySession {
        let source = AppleAppSource(projectID: UUID(), projectName: "Memory", rootPath: "/tmp/memory")
        let app = InstallableAppleApp(
            id: "memory", source: source,
            container: .init(kind: .project, relativePath: "Memory.xcodeproj"),
            scheme: "Memory", displayName: "Memory",
            configurations: [.init(platform: .iPhone, scheme: "Memory", productName: "Memory",
                                   bundleIdentifier: "local.harness.memory", signingStyle: signingStyle)])
        let device = PhysicalAppleDevice(id: "D1", name: "iPhone", modelName: "iPhone", osVersion: "27.0",
                                         connection: .wired, isPaired: true,
                                         isDeveloperModeEnabled: true, isBooted: true)
        let session = AppleAppLibrarySession(sources: [source], provider: Library(app: app, device: device))
        session.refresh()
        for _ in 0..<100 where session.isBusy { try? await Task.sleep(for: .milliseconds(10)) }
        return session
    }

    @Test func teamUnsetStillInstalls() async {
        let session = await session(signingStyle: .automatic)
        #expect(session.canInstall)
        #expect(session.installBlockReason == nil)
        #expect(session.selectedApp?.needsSigningSetup == false)
    }

    @Test func manualSigningStillBlocksWithItsReason() async {
        let session = await session(signingStyle: .manual)
        #expect(!session.canInstall)
        #expect(session.installBlockReason?.contains("Automatically manage signing") == true)
    }
}
