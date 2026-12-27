import Foundation
import Testing
@testable import SlidingCache

struct AcceptanceTests {
    @Test func readingBeforeTheOldExpiryExtendsItFurther() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        now = now.addingTimeInterval(8)
        #expect(cache.get(forKey: "a") == "v") // still alive, and this read should extend it
        now = now.addingTimeInterval(8) // 16s since insert, but only 8s since the read above
        #expect(cache.get(forKey: "a") == "v")
    }

    @Test func insertedAgeSecondsReflectsTheOriginalInsertTimeNotTheLastRead() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        now = now.addingTimeInterval(5)
        _ = cache.get(forKey: "a") // a read that slides the expiry...
        now = now.addingTimeInterval(5) // ...10s total since insert, 5s since that read
        #expect(cache.insertedAgeSeconds(forKey: "a") == 10)
    }
}
