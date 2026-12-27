import Foundation

/// Before a signed build that would register a brand-new App ID, a diagnostic count of how many distinct bundle
/// identifiers this Mac's local profile cache first saw within the last `windowDays` (2026-12-27,
/// eval/realistic21-20261227: realistic21's 4 consecutive `buildFailed(provisioningFailed)` only got classified
/// after the fact; this is the "notice before it happens" half). The Apple-side weekly new-App-ID limit (if any)
/// is unconfirmed, so this is never a hard block and the count is never treated as proof of a cause -- it is
/// surfaced as a caveated note only. Lives in HarnessCore so both the CLI (`PracticalTaskRunner`) and the GUI
/// (`WorkspaceStore`) get it automatically through the one shared `LocalPhysicalDeviceService.run` path, rather
/// than needing separate wiring in each.
public enum ProvisioningProfilePreflight {
    public struct Summary: Sendable, Equatable {
        /// Distinct bundle identifiers whose earliest known local profile was created within the window --
        /// a lower bound: a profile cached once and since deleted from this Mac is not counted (2026-12-27,
        /// same caveat already recorded in PROVISIONING-LIMIT-EVIDENCE-20261227.md).
        public let recentlyCreatedBundleIdentifierCount: Int
        public let windowDays: Int
        /// False when a profile already exists for the bundle identifier being built (any age): that is a
        /// reuse, not a new registration, regardless of the count above.
        public let isNewBundleIdentifier: Bool

        /// A caveated, non-blocking note; nil when there is nothing to flag (an existing bundle identifier, or
        /// none created recently).
        public var note: String? {
            guard isNewBundleIdentifier, recentlyCreatedBundleIdentifierCount > 0 else { return nil }
            return "過去\(windowDays)日間に新規作成されたbundle IDがローカルの確認範囲で\(recentlyCreatedBundleIdentifierCount)件あります" +
                "(Appleアカウント側の新規App ID週次上限は未確証のため、これは診断情報であり断定ではありません)。"
        }
    }

    /// `bundleIdentifier`: the one about to be built.
    public static func summary(
        bundleIdentifier: String, team: String? = nil, now: Date = .now, windowDays: Int = 7,
        directories: [URL] = ProvisioningProfileRenewal.profileDirectories
    ) -> Summary {
        let profiles = ProvisioningProfileRenewal.profiles(in: directories)
        // One entry per distinct app identifier, kept at its earliest known creation date -- a later renewal of
        // the same identifier (a fresh CreationDate, same bundle ID) must not look like a second new creation.
        var earliestByIdentifier: [String: Date] = [:]
        for profile in profiles {
            if let existing = earliestByIdentifier[profile.appIdentifier] {
                earliestByIdentifier[profile.appIdentifier] = min(existing, profile.createdAt)
            } else {
                earliestByIdentifier[profile.appIdentifier] = profile.createdAt
            }
        }
        let windowStart = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let recentCount = earliestByIdentifier.values.filter { $0 >= windowStart && $0 <= now }.count
        let alreadyExists = profiles.contains { ProvisioningProfileRenewal.matches($0, bundleIdentifier: bundleIdentifier, team: team) }
        return Summary(recentlyCreatedBundleIdentifierCount: recentCount, windowDays: windowDays,
                       isNewBundleIdentifier: !alreadyExists)
    }
}
