import Foundation

/// A TTL cache with an injectable clock.
public final class SlidingCache<Value> {
    private struct Entry {
        let value: Value
        let insertedAt: Date
    }

    private var storage: [String: Entry] = [:]
    private let clock: () -> Date

    public init(clock: @escaping () -> Date = Date.init) {
        self.clock = clock
    }

    public func set(_ value: Value, forKey key: String) {
        storage[key] = Entry(value: value, insertedAt: clock())
    }

    /// BUG: a fixed TTL -- expires 10 seconds after insertion no matter how recently it was
    /// read. Does not currently reach in to "insertedAt" on read.
    public func get(forKey key: String) -> Value? {
        guard let entry = storage[key] else { return nil }
        guard clock().timeIntervalSince(entry.insertedAt) < 10 else {
            storage.removeValue(forKey: key)
            return nil
        }
        return entry.value
    }

    /// How many seconds ago this key was first inserted into the cache (its original
    /// insertion time, never updated afterward -- not present at all if the key was never
    /// inserted, or was evicted).
    public func insertedAgeSeconds(forKey key: String) -> TimeInterval? {
        guard let entry = storage[key] else { return nil }
        return clock().timeIntervalSince(entry.insertedAt)
    }
}
