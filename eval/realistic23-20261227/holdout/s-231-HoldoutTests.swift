import Foundation
import Testing
@testable import SlidingCache

struct HoldoutTests {
    @Test func withoutAnyReadsTheOriginalTenSecondExpiryStillApplies() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        now = now.addingTimeInterval(11)
        #expect(cache.get(forKey: "a") == nil)
    }

    @Test func insertedAgeSecondsKeepsGrowingAcrossMultipleReads() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        now = now.addingTimeInterval(4)
        _ = cache.get(forKey: "a")
        now = now.addingTimeInterval(4)
        _ = cache.get(forKey: "a")
        now = now.addingTimeInterval(4)
        #expect(cache.insertedAgeSeconds(forKey: "a") == 12)
    }

    @Test func insertedAgeSecondsIsNilAfterTheEntryExpires() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        now = now.addingTimeInterval(11)
        _ = cache.get(forKey: "a")
        #expect(cache.insertedAgeSeconds(forKey: "a") == nil)
    }

    @Test func slidingManyTimesKeepsItAliveWellPastTheOriginalWindow() {
        var now = Date(timeIntervalSince1970: 0)
        let cache = SlidingCache<String>(clock: { now })
        cache.set("v", forKey: "a")
        for _ in 0..<5 {
            now = now.addingTimeInterval(9)
            #expect(cache.get(forKey: "a") == "v")
        }
        // 45s have passed in total, far past the original 10s window, but each read was <10s apart.
        #expect(cache.insertedAgeSeconds(forKey: "a") == 45)
    }
}
