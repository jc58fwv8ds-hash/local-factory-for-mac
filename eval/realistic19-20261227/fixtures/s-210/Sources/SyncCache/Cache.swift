import Foundation

/// A TTL cache with an injectable clock so tests are deterministic (no real-time dependence).
public final class Cache<Value> {
    private struct Entry {
        let value: Value
        let insertedAt: Date
        let ttl: TimeInterval
    }

    private var storage: [String: Entry] = [:]
    private let clock: () -> Date

    public init(clock: @escaping () -> Date = Date.init) {
        self.clock = clock
    }

    public func set(_ value: Value, forKey key: String, ttlSeconds: TimeInterval) {
        storage[key] = Entry(value: value, insertedAt: clock(), ttl: ttlSeconds)
    }

    /// Returns the value if present and not expired. BUG: when the entry is expired, this
    /// correctly returns nil, but it does not remove the stale entry from `storage` -- the
    /// caller has no direct way to force that removal, so `keys`/`activeCount` below keep
    /// reporting it as present until `set` overwrites that key again.
    public func get(forKey key: String) -> Value? {
        guard let entry = storage[key] else { return nil }
        let expired = clock().timeIntervalSince(entry.insertedAt) >= entry.ttl
        return expired ? nil : entry.value
    }

    /// All keys currently in storage, INCLUDING expired-but-not-yet-evicted ones (the bug).
    public var keys: [String] {
        Array(storage.keys)
    }

    public var activeCount: Int {
        keys.count
    }
}
