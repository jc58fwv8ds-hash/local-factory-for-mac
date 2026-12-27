import Foundation
import Testing
@testable import ShoppingList21

struct AcceptanceTests {
    @Test func addedItemIsLoadedBackByANewStoreInstance() {
        UserDefaults.standard.removeObject(forKey: "shopping.items")
        let store = ShoppingListStore()
        store.add(name: "りんご 🍎", quantity: 3)
        let reloaded = ShoppingListStore()
        #expect(reloaded.items.count == 1)
        #expect(reloaded.items[0].name == "りんご 🍎")
        #expect(reloaded.items[0].quantity == 3)
    }

    @Test func multipleItemsKeepInsertionOrder() {
        UserDefaults.standard.removeObject(forKey: "shopping.items")
        let store = ShoppingListStore()
        store.add(name: "牛乳", quantity: 1)
        store.add(name: "卵", quantity: 2)
        let items = ShoppingListStore().items
        #expect(items.count == 2)
        #expect(items[0].name == "牛乳")
        #expect(items[1].name == "卵")
    }

    @Test func emptyNameIsNotAdded() {
        UserDefaults.standard.removeObject(forKey: "shopping.items")
        let store = ShoppingListStore()
        store.add(name: "", quantity: 1)
        #expect(ShoppingListStore().items.isEmpty)
    }

    @Test func nonPositiveQuantityIsNotAdded() {
        UserDefaults.standard.removeObject(forKey: "shopping.items")
        let store = ShoppingListStore()
        store.add(name: "パン", quantity: 0)
        store.add(name: "パン", quantity: -1)
        #expect(ShoppingListStore().items.isEmpty)
    }

    @Test func freshStoreHasNoItems() {
        UserDefaults.standard.removeObject(forKey: "shopping.items")
        #expect(ShoppingListStore().items.isEmpty)
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsEmpty() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "shopping.items")
        #expect(ShoppingListStore().items.isEmpty)
    }
}
