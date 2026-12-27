import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// Traces the signing-preflight note (ProvisioningProfilePreflight, eval/realistic21-20261227) end to end: it is
/// attached to `PhysicalDeviceServiceError.buildFailed`'s `rawLog` in `LocalPhysicalDeviceService+Build.swift`,
/// then must actually reach the chat the person reads, not just a log field only the CLI's summary.json sees.
/// 2026-12-28 (監督 instruction): traced the real code path (WorkspaceStore+DeviceChat.swift's `runOnDevice`
/// catch block uses `error.localizedDescription`, which for a `LocalizedError` is its `errorDescription`, which
/// already embeds the note) and confirmed with this behavioral test that no change to the display path was
/// needed -- the note was already reaching the GUI chat before this commit, this test just pins the invariant.
extension AutopilotConsumptionTests {
    /// A fake device provider whose signed build always fails with a provisioning error carrying a preflight
    /// note in its `rawLog`, the same shape `LocalPhysicalDeviceService+Build.swift` produces for real.
    private final class ProvisioningFailureWithPreflightNote: PhysicalDeviceProviding, @unchecked Sendable {
        let device = PhysicalAppleDevice(id: "22222222-2222-2222-2222-222222222222", name: "iPhone", modelName: "iPhone",
                                         osVersion: "27.0", connection: .wired, isPaired: true, isDeveloperModeEnabled: true,
                                         isBooted: true, reachability: .available)
        let note = "過去7日間に新規作成されたbundle IDがローカルの確認範囲で11件あります(診断情報であり断定ではありません)"

        func listDevices() async throws -> [PhysicalAppleDevice] { [device] }
        func inspect(rootPath: String, device: PhysicalAppleDevice) async throws -> PhysicalDeviceReadiness {
            PhysicalDeviceReadiness(
                device: device,
                project: .init(containerName: "A.xcodeproj", scheme: "A", productName: "A", bundleIdentifier: "local.harness.a",
                               signingStyle: .automatic, developmentTeam: "ABCDE12345", isIOSApplication: true),
                requirements: [],
                preparation: .init(deviceIdentifier: device.deviceIdentifier, pairing: .met, tunnel: .met, developerMode: .met,
                                   ddiServices: .met, passcode: .met))
        }
        func run(rootPath: String, device: PhysicalAppleDevice,
                 onStage: @escaping @Sendable (PhysicalDeviceRunStage) async -> Void) async throws -> PhysicalDeviceRunReport {
            throw PhysicalDeviceServiceError.buildFailed(.provisioningFailed, rawLog: "[事前診断] \(note) / xcodebuild: ...")
        }
    }

    @Test func aProvisioningFailureCarriesThePreflightNoteAllTheWayIntoTheChatTheUserReads() async throws {
        let provider = ProvisioningFailureWithPreflightNote()
        let fixture = try Fixture(projects: [("お試しアプリ", "")], phone: provider)
        defer { fixture.close() }
        let project = try fixture.project("お試しアプリ")
        fixture.store.library.select(project.id)
        fixture.store.workspaceMode = .code
        fixture.store.instruction = "iPhone に入れて"

        #expect(fixture.store.submitDeviceRun())
        let sawNote = await fixture.waitFor { fixture.messages(project.id).contains { $0.contains(provider.note) } }
        #expect(sawNote, "the preflight note must reach the project chat, not stop at an internal rawLog field: \(fixture.messages(project.id))")
    }
}
