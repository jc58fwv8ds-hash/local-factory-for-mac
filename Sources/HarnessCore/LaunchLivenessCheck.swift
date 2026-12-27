import Foundation

/// Confirms a launched process actually stays up, instead of trusting the launch command's own
/// exit code alone (2026-12-27, eval/device-self-repair-live-20261227): `devicectl device process
/// launch` reports success as soon as the launch request itself is accepted, even when the
/// process terminates moments later -- confirmed live twice (an app calling `exit(0)` and one
/// calling `fatalError` in its own init both reported "installed-and-launched"), and independently
/// corroborated by a real on-device observation of an app opening and immediately closing.
public struct LaunchLivenessChecker: Sendable {
    public let sampleCount: Int
    private let sampleInterval: Duration
    private let sleep: @Sendable (Duration) async -> Void

    public init(
        sampleCount: Int = 3,
        sampleInterval: Duration = .seconds(1),
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.sampleCount = max(1, sampleCount)
        self.sampleInterval = sampleInterval
        self.sleep = sleep
    }

    /// Waits `sampleInterval`, then calls `isRunning`, `sampleCount` times -- a plain bounded loop,
    /// structurally incapable of running forever. Reports alive only when every sample found the
    /// process running; stops at the first absent sample instead of waiting out the rest of the
    /// budget, so a process seen once then gone is correctly treated as an early exit, not a
    /// transient blip to wait past.
    public func staysAlive(isRunning: @Sendable () async -> Bool) async -> Bool {
        for _ in 0..<sampleCount {
            await sleep(sampleInterval)
            guard await isRunning() else { return false }
        }
        return true
    }
}
