import Foundation

/// Fetches records through the cache so repeated requests for the same key within its TTL
/// don't hit the network layer again (the network layer itself is out of scope for this task;
/// callers inject the already-fetched value through `prime`, as a real backend client would
/// after a network round trip).
public final class SyncClient {
    public let cache: Cache<String>

    public init(clock: @escaping () -> Date = Date.init) {
        self.cache = Cache(clock: clock)
    }

    public func prime(key: String, value: String, ttlSeconds: TimeInterval) {
        cache.set(value, forKey: key, ttlSeconds: ttlSeconds)
    }

    public func fetch(key: String) -> String? {
        cache.get(forKey: key)
    }

    /// How many records this client still considers "pending sync" (i.e. cached and not yet
    /// expired). Relies on `cache.activeCount`, so it inherits the eviction bug: expired
    /// entries that were never re-fetched keep inflating this count.
    public var pendingSyncCount: Int {
        cache.activeCount
    }
}
