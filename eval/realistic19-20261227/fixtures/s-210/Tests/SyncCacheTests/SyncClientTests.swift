import Foundation
import Testing
@testable import SyncCache

struct SyncClientTests {
    @Test func freshValueIsReturned() {
        var now = Date(timeIntervalSince1970: 0)
        let client = SyncClient(clock: { now })
        client.prime(key: "a", value: "hello", ttlSeconds: 10)
        now = now.addingTimeInterval(5)
        #expect(client.fetch(key: "a") == "hello")
    }

    @Test func expiredValueIsNotReturned() {
        var now = Date(timeIntervalSince1970: 0)
        let client = SyncClient(clock: { now })
        client.prime(key: "a", value: "hello", ttlSeconds: 10)
        now = now.addingTimeInterval(11)
        #expect(client.fetch(key: "a") == nil)
    }

    @Test func missingKeyReturnsNil() {
        let client = SyncClient()
        #expect(client.fetch(key: "nope") == nil)
    }
}
