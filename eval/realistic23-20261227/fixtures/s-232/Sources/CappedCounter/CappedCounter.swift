/// Tracks a running value that must never exceed a maximum, plus how many times `increment`
/// was ever called in total (regardless of whether the value actually changed).
public final class CappedCounter {
    public let maxValue: Int
    public private(set) var value: Int = 0

    public init(maxValue: Int) {
        self.maxValue = maxValue
    }

    /// BUG: does not cap at all -- value can exceed maxValue.
    public func increment(by amount: Int) {
        value += amount
    }
}
