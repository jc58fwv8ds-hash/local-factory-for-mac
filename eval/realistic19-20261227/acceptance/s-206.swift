import Foundation
import Testing
@testable import Notepad19

struct AcceptanceTests {
    @Test func savedTextIsLoadedBackByANewStoreInstance() {
        UserDefaults.standard.removeObject(forKey: "note.data")
        let store = NoteStore()
        store.save("こんにちは 🎉")
        let reloaded = NoteStore()
        #expect(reloaded.load() == "こんにちは 🎉")
    }

    @Test func emptyStringRoundTrips() {
        UserDefaults.standard.removeObject(forKey: "note.data")
        let store = NoteStore()
        store.save("")
        #expect(NoteStore().load() == "")
    }

    @Test func loadWithNothingSavedReturnsEmptyString() {
        UserDefaults.standard.removeObject(forKey: "note.data")
        #expect(NoteStore().load() == "")
    }

    @Test func savingReplacesThePreviousContent() {
        UserDefaults.standard.removeObject(forKey: "note.data")
        let store = NoteStore()
        store.save("first")
        store.save("second")
        #expect(NoteStore().load() == "second")
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsEmpty() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "note.data")
        #expect(NoteStore().load() == "")
    }
}
