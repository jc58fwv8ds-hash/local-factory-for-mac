import Testing
@testable import SessionLog

struct HoldoutTests {
    @Test func theCapIsPerSessionNotGlobal() {
        let log = SessionLog()
        log.recordEvent(session: "s1", event: "1a")
        log.recordEvent(session: "s1", event: "1b")
        log.recordEvent(session: "s2", event: "2a")
        // s2 has only 1 event; a global-count cap would wrongly start dropping here.
        #expect(log.events(for: "s1") == ["1a", "1b"])
        #expect(log.events(for: "s2") == ["2a"])
    }

    @Test func totalEventsRecordedSumsAcrossAllSessionsLifetime() {
        let log = SessionLog()
        for e in ["a", "b", "c", "d"] { log.recordEvent(session: "s1", event: e) }
        log.recordEvent(session: "s2", event: "x")
        #expect(log.totalEventsRecorded() == 5)
    }

    @Test func aSessionWithExactlyThreeEventsKeepsAllOfThem() {
        let log = SessionLog()
        for e in ["a", "b", "c"] { log.recordEvent(session: "s1", event: e) }
        #expect(log.events(for: "s1") == ["a", "b", "c"])
        #expect(log.totalEventsRecorded() == 3)
    }

    @Test func anUnknownSessionReturnsAnEmptyEventList() {
        #expect(SessionLog().events(for: "nope").isEmpty)
    }
}
