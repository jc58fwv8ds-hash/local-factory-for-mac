import Testing
@testable import SessionLog

struct AcceptanceTests {
    @Test func eachSessionKeepsOnlyTheLastThreeEvents() {
        let log = SessionLog()
        for e in ["a", "b", "c", "d"] {
            log.recordEvent(session: "s1", event: e)
        }
        #expect(log.events(for: "s1") == ["b", "c", "d"])
    }

    @Test func totalEventsRecordedCountsCallsEvenAfterSomeAreDroppedByTheCap() {
        let log = SessionLog()
        for e in ["a", "b", "c", "d"] {
            log.recordEvent(session: "s1", event: e)
        }
        #expect(log.totalEventsRecorded() == 4)
    }
}
