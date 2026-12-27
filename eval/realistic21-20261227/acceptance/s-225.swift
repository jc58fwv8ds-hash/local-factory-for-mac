import Foundation
import Testing
@testable import IntervalTimer25

struct AcceptanceTests {
    @Test func freshStoreIsIdleWithZeroSessions() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        let store = IntervalTimerStore(now: { Date(timeIntervalSince1970: 0) })
        #expect(store.phase == .idle)
        #expect(store.completedSessionCount == 0)
    }

    @Test func startingASessionEntersWorkingPhase() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        let store = IntervalTimerStore(now: { Date(timeIntervalSince1970: 1_000) })
        store.startSession()
        #expect(store.phase == .working)
    }

    @Test func workingPhaseAutomaticallyMovesToRestingAfter1500Seconds() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        var now = Date(timeIntervalSince1970: 2_000)
        let store = IntervalTimerStore(now: { now })
        store.startSession()
        now = now.addingTimeInterval(1500)
        #expect(store.phase == .resting)
    }

    @Test func fullSessionCompletesAndIncrementsCount() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        var now = Date(timeIntervalSince1970: 3_000)
        let store = IntervalTimerStore(now: { now })
        store.startSession()
        now = now.addingTimeInterval(1800)
        #expect(store.phase == .idle)
        #expect(store.completedSessionCount == 1)
    }

    @Test func interruptingAWorkingSessionDoesNotCountItAsCompleted() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        var now = Date(timeIntervalSince1970: 4_000)
        let store = IntervalTimerStore(now: { now })
        store.startSession()
        now = now.addingTimeInterval(600)
        store.startSession() // interrupts the first session
        #expect(store.completedSessionCount == 0)
        #expect(store.phase == .working)
    }

    @Test func stateSurvivesANewInstanceWhileWorking() {
        UserDefaults.standard.removeObject(forKey: "interval.state")
        var now = Date(timeIntervalSince1970: 5_000)
        let store = IntervalTimerStore(now: { now })
        store.startSession()
        now = now.addingTimeInterval(1500)
        let reloaded = IntervalTimerStore(now: { now })
        #expect(reloaded.phase == .resting)
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsFreshState() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "interval.state")
        let store = IntervalTimerStore(now: { Date(timeIntervalSince1970: 0) })
        #expect(store.phase == .idle)
        #expect(store.completedSessionCount == 0)
    }
}
