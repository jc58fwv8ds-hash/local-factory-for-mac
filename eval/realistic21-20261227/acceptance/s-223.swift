import Foundation
import Testing
@testable import Contacts23

struct AcceptanceTests {
    @Test func addedContactIsLoadedBackByANewStoreInstance() {
        UserDefaults.standard.removeObject(forKey: "contacts.items")
        let store = ContactStore()
        #expect(store.add(name: "田中太郎", phone: "090-1234-5678"))
        let reloaded = ContactStore()
        #expect(reloaded.contacts.count == 1)
        #expect(reloaded.contacts[0].name == "田中太郎")
        #expect(reloaded.contacts[0].phone == "090-1234-5678")
    }

    @Test func multipleContactsKeepInsertionOrder() {
        UserDefaults.standard.removeObject(forKey: "contacts.items")
        let store = ContactStore()
        _ = store.add(name: "佐藤", phone: "")
        _ = store.add(name: "鈴木", phone: "080-0000-0000")
        let contacts = ContactStore().contacts
        #expect(contacts.count == 2)
        #expect(contacts[0].name == "佐藤")
        #expect(contacts[1].name == "鈴木")
    }

    @Test func emptyNameIsRejectedAndNotAdded() {
        UserDefaults.standard.removeObject(forKey: "contacts.items")
        let store = ContactStore()
        #expect(store.add(name: "", phone: "090-0000-0000") == false)
        #expect(ContactStore().contacts.isEmpty)
    }

    @Test func whitespaceOnlyNameIsRejectedAndNotAdded() {
        UserDefaults.standard.removeObject(forKey: "contacts.items")
        let store = ContactStore()
        #expect(store.add(name: "   ", phone: "") == false)
        #expect(ContactStore().contacts.isEmpty)
    }

    @Test func emptyPhoneIsAllowed() {
        UserDefaults.standard.removeObject(forKey: "contacts.items")
        let store = ContactStore()
        #expect(store.add(name: "山田", phone: ""))
        #expect(ContactStore().contacts.count == 1)
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsEmpty() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "contacts.items")
        #expect(ContactStore().contacts.isEmpty)
    }
}
