import Foundation
import Testing
@testable import SyncCache

/// These describe the requested fix (expired entries must actually be evicted from storage
/// when accessed, not just hidden from `get`). They fail on the baseline code and must pass
/// after the model's edit.
struct EvictionTests {
    @Test func accessingAnExpiredKeyRemovesItFromStorage() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = Cache<String>(clock: { now })
        cache.set("v", forKey: "a", ttlSeconds: 10)
        now = now.addingTimeInterval(11)
        _ = cache.get(forKey: "a")
        #expect(cache.activeCount == 0)
        #expect(!cache.keys.contains("a"))
    }

    @Test func pendingSyncCountDropsAfterExpiredKeyIsAccessed() {
        var now = Date(timeIntervalSince1970: 0)
        let client = SyncClient(clock: { now })
        client.prime(key: "a", value: "hello", ttlSeconds: 10)
        client.prime(key: "b", value: "world", ttlSeconds: 100)
        now = now.addingTimeInterval(11)
        _ = client.fetch(key: "a")
        #expect(client.pendingSyncCount == 1)
    }

    @Test func unaccessedExpiredKeysDoNotCountAsActiveEither() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = Cache<String>(clock: { now })
        cache.set("v1", forKey: "a", ttlSeconds: 10)
        cache.set("v2", forKey: "b", ttlSeconds: 10)
        now = now.addingTimeInterval(11)
        #expect(cache.activeCount == 0)
    }
}
