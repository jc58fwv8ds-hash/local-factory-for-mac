/// Records the most recent events for each session, independently of other sessions.
public final class SessionLog {
    private var events: [String: [String]] = [:]

    public init() {}

    /// BUG: does not cap the number of events kept per session at all.
    public func recordEvent(session: String, event: String) {
        events[session, default: []].append(event)
    }

    public func events(for session: String) -> [String] {
        events[session] ?? []
    }

    public func totalEventsRecorded() -> Int {
        events.values.reduce(0) { $0 + $1.count }
    }
}
