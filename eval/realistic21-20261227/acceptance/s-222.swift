import Foundation
import Testing
@testable import Countdown22

struct AcceptanceTests {
    @Test func freshStoreStartsAt60AndNotRunning() {
        UserDefaults.standard.removeObject(forKey: "countdown.state")
        let store = CountdownStore(now: { Date(timeIntervalSince1970: 0) })
        #expect(store.remainingSeconds == 60)
        #expect(!store.isRunning)
    }

    @Test func runningCountdownDecreasesByElapsedWallClockTime() {
        UserDefaults.standard.removeObject(forKey: "countdown.state")
        var now = Date(timeIntervalSince1970: 1_000)
        let store = CountdownStore(now: { now })
        store.start()
        now = now.addingTimeInterval(25)
        #expect(store.remainingSeconds == 35)
    }

    @Test func pausingFreezesTheRemainingTime() {
        UserDefaults.standard.removeObject(forKey: "countdown.state")
        var now = Date(timeIntervalSince1970: 2_000)
        let store = CountdownStore(now: { now })
        store.start()
        now = now.addingTimeInterval(10)
        store.pause()
        now = now.addingTimeInterval(100)
        #expect(store.remainingSeconds == 50)
        #expect(!store.isRunning)
    }

    @Test func remainingSecondsNeverGoesBelowZero() {
        UserDefaults.standard.removeObject(forKey: "countdown.state")
        var now = Date(timeIntervalSince1970: 3_000)
        let store = CountdownStore(now: { now })
        store.start()
        now = now.addingTimeInterval(999)
        #expect(store.remainingSeconds == 0)
    }

    @Test func stateSurvivesANewInstanceWhileRunning() {
        UserDefaults.standard.removeObject(forKey: "countdown.state")
        var now = Date(timeIntervalSince1970: 4_000)
        let store = CountdownStore(now: { now })
        store.start()
        now = now.addingTimeInterval(30)
        let reloaded = CountdownStore(now: { now })
        #expect(reloaded.remainingSeconds == 30)
        #expect(reloaded.isRunning)
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsFreshState() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "countdown.state")
        let store = CountdownStore(now: { Date(timeIntervalSince1970: 0) })
        #expect(store.remainingSeconds == 60)
        #expect(!store.isRunning)
    }
}
