import Foundation

/// `Data` built up from a `Pipe`'s `readabilityHandler` (a different queue than the one reading `take()`), guarded
/// by its own lock since it is read and written from different places by design, not by accident.
final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
    func take() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}
