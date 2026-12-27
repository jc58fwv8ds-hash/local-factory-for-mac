import Foundation
import Testing
@testable import ExpenseLog19

struct AcceptanceTests {
    @Test func totalAndCountAccumulateAcrossAdds() {
        UserDefaults.standard.removeObject(forKey: "expense.records")
        let store = ExpenseStore()
        store.add(amount: 1200, memo: "lunch")
        store.add(amount: 300.5, memo: "coffee")
        #expect(store.count == 2)
        #expect(store.total == 1500.5)
    }

    @Test func nonPositiveAmountsAreIgnored() {
        UserDefaults.standard.removeObject(forKey: "expense.records")
        let store = ExpenseStore()
        store.add(amount: 0, memo: "zero")
        store.add(amount: -5, memo: "negative")
        store.add(amount: 10, memo: "valid")
        #expect(store.count == 1)
        #expect(store.total == 10)
    }

    @Test func totalAndCountPersistAcrossNewStoreInstances() {
        UserDefaults.standard.removeObject(forKey: "expense.records")
        let store = ExpenseStore()
        store.add(amount: 500, memo: "a")
        store.add(amount: 500, memo: "b")
        let reopened = ExpenseStore()
        #expect(reopened.count == 2)
        #expect(reopened.total == 1000)
    }

    @Test func freshStoreWithNothingSavedStartsAtZero() {
        UserDefaults.standard.removeObject(forKey: "expense.records")
        let store = ExpenseStore()
        #expect(store.count == 0)
        #expect(store.total == 0)
    }
}
