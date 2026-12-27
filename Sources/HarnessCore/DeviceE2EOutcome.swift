import Foundation

/// A three-way result for an end-to-end device check, instead of the implicit "didn't throw = pass" convention
/// (2026-12-28, chappy実コード監査 P0): a missing device or an unmet precondition is neither a pass nor a code
/// defect, and must never print or log as if the full chain had been verified.
public enum DeviceE2EOutcome: Sendable, Equatable {
    /// The chain was actually exercised through to the claimed point.
    case passed(detail: String)
    /// A precondition (no device, device not ready) stopped the check before it could exercise anything --
    /// this is not evidence the chain works, and must never be reported as a pass.
    case inconclusive(reason: String)
    /// Something in the chain itself (signing, build, install, launch) failed.
    case failed(reason: String)

    /// A single, unambiguous, greppable line -- the word PASS never appears outside `.passed`, and vice versa.
    public var summaryLine: String {
        switch self {
        case .passed(let detail): "RESULT: PASS — \(detail)"
        case .inconclusive(let reason): "RESULT: INCONCLUSIVE — \(reason)"
        case .failed(let reason): "RESULT: FAIL — \(reason)"
        }
    }
}

/// Keeps a failed check's project where it can actually be found afterward (2026-12-28, chappy実コード監査
/// P0): the prior code claimed "project kept at <path>" while that same path was a scratch directory already
/// scheduled for `defer`-based removal -- the claim was never true. This copies it out to a separate, persistent
/// location first, so the claim and the file's actual existence agree.
public enum FailureEvidencePreserver {
    public static func evidenceRoot(fileManager: FileManager = .default) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harness/device-e2e-failures", isDirectory: true)
    }

    /// Copies `source` into a fresh, uniquely named folder under `evidenceRoot`; returns the copy's path, or nil
    /// if the copy itself could not be made (the caller must say so rather than claiming a path that isn't real).
    @discardableResult
    public static func preserve(
        projectAt source: URL, reason: String, now: Date = .now,
        evidenceRoot: URL = evidenceRoot(), fileManager: FileManager = .default
    ) -> URL? {
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "")
        let destination = evidenceRoot.appendingPathComponent("\(stamp)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        do {
            try fileManager.createDirectory(at: evidenceRoot, withIntermediateDirectories: true)
            try fileManager.copyItem(at: source, to: destination)
            try reason.write(to: destination.appendingPathComponent("FAILURE-REASON.txt"), atomically: true, encoding: .utf8)
            return destination
        } catch {
            return nil
        }
    }
}
