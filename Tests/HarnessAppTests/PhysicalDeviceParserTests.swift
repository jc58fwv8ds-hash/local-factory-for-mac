import Foundation
import HarnessCore
import Testing

struct PhysicalDeviceParserTests {
    private func device(reality: String?, udid: String) -> String {
        let reality = reality.map { "\"reality\": \"\($0)\"," } ?? ""
        return """
        {"identifier": "\(UUID().uuidString)",
         "hardwareProperties": {\(reality) "platform": "iOS", "deviceType": "iPhone", "udid": "\(udid)"},
         "deviceProperties": {"name": "テストの iPhone", "osVersionNumber": "27.0.1"},
         "connectionProperties": {"pairingState": "paired", "tunnelState": "disconnected"}}
        """
    }

    /// 2026-10-18: a paired iPhone whose tunnel is not up reports no `reality`; it is still a real device.
    @Test func realDeviceBeforeItsTunnelIsUpCountsAndSimulatorsDoNot() {
        let json = """
        {"result": {"devices": [\(device(reality: nil, udid: "00008150-000A1B2C3D4E5F60")),
                                \(device(reality: "simulated", udid: "5A1B2C3D-0000-4000-8000-000000000001"))]}}
        """
        let devices = PhysicalDeviceParser.devices(from: Data(json.utf8))
        #expect(devices.count == 1)
        #expect(devices.first?.platform == .iPhone)
        #expect(devices.first?.modelName == "iPhone")
    }

    /// 2026-12-17: tunnelState "disconnected" with a localNetwork transport is devicectl
    /// "available (paired)" (tunnel connects on demand), not unreachable. No transport is.
    @Test func disconnectedTunnelWithTransportIsAvailable() {
        func json(transport: String?) -> String {
            let t = transport.map { "\"transportType\": \"\($0)\"," } ?? ""
            return "{\"result\": {\"devices\": [{\"identifier\": \"\(UUID().uuidString)\", "
                + "\"hardwareProperties\": {\"reality\": \"physical\", \"platform\": \"iOS\", \"deviceType\": \"iPhone\", \"udid\": \"00008120-001469462E58201E\"}, "
                + "\"deviceProperties\": {\"name\": \"iPhone\", \"osVersionNumber\": \"27.0.1\"}, "
                + "\"visibilityClass\": \"default\", "
                + "\"connectionProperties\": {\"pairingState\": \"paired\", \(t) \"tunnelState\": \"disconnected\", "
                + "\"lastConnectionDate\": \"2026-12-17T12:49:00.000Z\"}}]}}"
        }
        #expect(PhysicalDeviceParser.devices(from: Data(json(transport: "localNetwork").utf8)).first?.reachability == .available)
        #expect(PhysicalDeviceParser.devices(from: Data(json(transport: nil).utf8)).first?.reachability == .unavailable)
    }
}

/// 2026-10-18: Xcode 27 words a missing Apple Account as `No Account for Team "…"`.
@Test func xcode27MissingAccountIsRecognised() {
    let output = #"error: No Account for Team "ABCDE12345". Add a new account in Accounts settings or verify that your accounts have valid credentials."#
    #expect(PhysicalDeviceBuildFailureClassifier.classify(output) == .accountMissing)
    #expect(PhysicalDeviceBuildFailureClassifier.classify("/p/App/SpeechListener.swift:64:42: error: sending 'buffer' risks causing data races") == .codeError)
}

/// 2026-12-28 night (false-success/misclassification sweep, 監督 instruction): a real xcodebuild log for a
/// genuine Swift compile error routinely contains earlier boilerplate mentioning "provisioning profile" (the
/// signing-resolution step that already succeeded before CompileSwift ran) -- before this fix,
/// PhysicalDeviceBuildFailureClassifier.classify checked `.provisioningFailed` before `.codeError`, so this
/// realistic log was misclassified as provisioningFailed: a genuinely unfixable-by-retry compile error was
/// marked retryable (wasting the retry budget) and shown the wrong guidance text ("check Signing &
/// Capabilities" instead of "say 直して"). Reproduced against this exact log before the fix (confirmed
/// failing), fixed by checking the compile-error signal first (see the function's own comment for why that
/// ordering is safe for every other real case), and this test now pins the fixed behavior.
@Test func aRealCompileErrorLogIsNotMisclassifiedAsProvisioningFailedByItsOwnSigningBoilerplate() {
    let realisticLog = """
    Build settings from command line:
        DEVELOPMENT_TEAM = ABCDE12345

    CheckProvisioningProfile /path/to/App.app
        Selected provisioning profile: "iOS Team Provisioning Profile: local.harness.sample" (expires 2027-01-01)
        Signing identity: "Apple Development: Taro Yamada (ABCDE12345)"
    Automatic signing is enabled; provisioning profile resolution completed successfully.

    CompileSwift normal arm64 /path/to/App/ContentView.swift
    /path/to/App/ContentView.swift:42:13: error: cannot find 'undefinedSymbol' in scope
            let x = undefinedSymbol
                    ^~~~~~~~~~~~~~~

    ** BUILD FAILED **
    """
    #expect(PhysicalDeviceBuildFailureClassifier.classify(realisticLog) == .codeError)
}

/// Regression guard for the reordering above: a genuine provisioningFailed log (no compile diagnostic at all)
/// must still classify correctly -- moving the compile-error check first must not have broken the ordinary
/// case it used to handle.
@Test func aGenuineProvisioningFailureWithNoCompileErrorStillClassifiesCorrectly() {
    let log = """
    Build settings from command line:
        DEVELOPMENT_TEAM = ABCDE12345
    error: Failed to register bundle identifier.
    The app identifier "local.harness.sample" cannot be registered to your development team because it is not available.
    ** BUILD FAILED **
    """
    #expect(PhysicalDeviceBuildFailureClassifier.classify(log) == .provisioningFailed)
}

/// 2026-12-28 night (systematic pairwise sweep of the remaining categories, 監督 instruction): a genuine
/// destinationUnavailable failure's own log still carries the "Signing certificate \"X\" selected
/// automatically" info line that precedes every build (signing resolves before the destination/install step
/// is even attempted) -- before this fix, that innocuous info line alone matched the bare "signing
/// certificate \"" check and preempted the real, retryable destinationUnavailable classification with a
/// wrong, stopEarly certificateMissing. Reproduced failing before the fix (classified as certificateMissing);
/// this test now pins the corrected classification.
@Test func aDestinationFailureIsNotPreemptedByItsOwnSuccessfulCertificateSelectionInfoLine() {
    let log = """
    Signing certificate "Apple Development: Taro Yamada (ABCDE12345)" selected automatically.
    ** CHECK DEPENDENCIES SUCCEEDED **
    error: Unable to install "App.app" on device -- destination is unavailable.
    ** BUILD FAILED **
    """
    #expect(PhysicalDeviceBuildFailureClassifier.classify(log) == .destinationUnavailable)
}

/// 2026-12-28 night: a build that fails for a genuinely unrelated, uncategorized reason (here, a linker
/// error -- undefined symbols) still carries the "Selected provisioning profile: ..." info line that
/// precedes every build attempt regardless of what eventually fails -- before this fix, that innocuous line
/// alone matched the bare "provisioning profile" check and the real failure was misclassified as
/// provisioningFailed (retryable) instead of generic (stopEarly), wasting the retry budget on a cause
/// retrying can never fix. Reproduced failing before the fix (classified as provisioningFailed); this test
/// now pins the corrected classification.
@Test func anUnrelatedLinkerFailureIsNotMisclassifiedAsProvisioningFailedByItsOwnProfileSelectionInfoLine() {
    let log = """
    Build settings from command line:
        DEVELOPMENT_TEAM = ABCDE12345
    CheckProvisioningProfile /path/to/App.app
        Selected provisioning profile: "iOS Team Provisioning Profile: local.harness.sample" (expires 2027-01-01)
    Ld /path/to/DerivedData/Build/Products/Debug-iphoneos/App.app/App normal arm64
        Undefined symbols for architecture arm64:
          "_OBJC_CLASS_$_SomeMissingClass", referenced from:
    The following build commands failed:
        Ld /path/to/DerivedData/Build/Products/Debug-iphoneos/App.app/App normal arm64
    ** BUILD FAILED **
    """
    #expect(PhysicalDeviceBuildFailureClassifier.classify(log) == .generic)
}

/// Regression guard: the existing real-world wording ("error: Unable to find a destination matching the
/// provisioning profile.", already used elsewhere in this codebase, see
/// PhysicalDeviceInstallLaunchRetryTests.swift) carries BOTH "provisioning profile" and "error:" on the same
/// line -- the same-line requirement added above must not stop matching this genuine case.
@Test func aGenuineProvisioningFailureWordedAsADestinationMismatchStillClassifiesAsProvisioningFailed() {
    #expect(PhysicalDeviceBuildFailureClassifier.classify(
        "error: Unable to find a destination matching the provisioning profile.") == .provisioningFailed)
}
