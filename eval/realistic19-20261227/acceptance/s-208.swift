import Foundation
import Testing
@testable import Habit19

struct AcceptanceTests {
    private let day: TimeInterval = 86_400

    @Test func freshStoreHasZeroStreak() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        let store = HabitStore(dateProvider: { Date(timeIntervalSince1970: 0) })
        #expect(store.currentStreak == 0)
    }

    @Test func markingTodayGivesStreakOfOne() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        let store = HabitStore(dateProvider: { Date(timeIntervalSince1970: 10 * 86_400) })
        store.markDoneToday()
        #expect(store.currentStreak == 1)
    }

    @Test func markingTwiceOnTheSameDayStaysAtOne() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        let today = Date(timeIntervalSince1970: 10 * 86_400)
        let store = HabitStore(dateProvider: { today })
        store.markDoneToday()
        store.markDoneToday()
        #expect(store.currentStreak == 1)
    }

    @Test func consecutiveDaysIncrementTheStreak() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        var now = Date(timeIntervalSince1970: 10 * 86_400)
        let store = HabitStore(dateProvider: { now })
        store.markDoneToday()
        now = now.addingTimeInterval(day)
        store.markDoneToday()
        now = now.addingTimeInterval(day)
        store.markDoneToday()
        #expect(store.currentStreak == 3)
    }

    @Test func aSkippedDayResetsTheStreakToOne() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        var now = Date(timeIntervalSince1970: 10 * 86_400)
        let store = HabitStore(dateProvider: { now })
        store.markDoneToday()
        now = now.addingTimeInterval(day)
        store.markDoneToday()
        now = now.addingTimeInterval(3 * day)
        store.markDoneToday()
        #expect(store.currentStreak == 1)
    }

    @Test func streakPersistsAcrossNewStoreInstancesWithTheSameDateProvider() {
        UserDefaults.standard.removeObject(forKey: "habit.records")
        var now = Date(timeIntervalSince1970: 10 * 86_400)
        HabitStore(dateProvider: { now }).markDoneToday()
        now = now.addingTimeInterval(day)
        let reopened = HabitStore(dateProvider: { now })
        reopened.markDoneToday()
        #expect(reopened.currentStreak == 2)
    }
}
