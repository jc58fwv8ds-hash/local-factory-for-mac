/// Waits by turns of the main thread, not by the clock: another test may hold that thread for seconds, and what is waited for
/// needs it as much as the wait does (2026-12-24: a 2-second limit ran out that way once in several whole runs).
@MainActor func waitInTurns(until condition: @MainActor () async -> Bool) async throws {
    for _ in 0..<400 {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
}
