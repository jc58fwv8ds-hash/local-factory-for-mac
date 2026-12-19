import Foundation

/// Examiner activation-value measurement (2026-12-19, review follow-up after the s-171 false
/// success): RiskSignals above gates the examiner off for about two thirds of changes to save
/// time, but that gate's own miss rate was never measured — only "the gate flags half of past
/// false successes," which says nothing about what the UNFLAGGED half contains. A fixed
/// fraction of the low-risk (gate-skipped) group still runs the examiner, strictly for
/// measurement: its finding is recorded (examinerLowRiskSample) and never repaired, so the
/// skipped group's actual production behaviour — and the time/cost the gate is supposed to be
/// saving — stays exactly what it would be without this flag. Sampling is a stable hash of the
/// task's own id, not a random draw: the same (id, rate) always samples the same way, so a
/// rerun or a rate change is reproducible and auditable instead of noisy.
package enum LowRiskSampling {
    package static func included(taskID: String, rate: Double) -> Bool {
        guard rate > 0, !taskID.isEmpty else { return false }
        return Double(fnv1a(taskID) % 10_000) / 10_000 < min(1, rate)
    }

    static func fnv1a(_ s: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in s.utf8 { hash ^= UInt64(byte); hash = hash &* 0x0000_0100_0000_01b3 }
        return hash
    }
}
