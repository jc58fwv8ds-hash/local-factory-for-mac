import Testing
@testable import CappedCounter

struct AcceptanceTests {
    @Test func valueNeverExceedsMaxValue() {
        let counter = CappedCounter(maxValue: 10)
        counter.increment(by: 7)
        counter.increment(by: 7)
        #expect(counter.value == 10)
    }

    @Test func attemptsMadeCountsCallsEvenWhenAlreadyAtTheCap() {
        let counter = CappedCounter(maxValue: 5)
        counter.increment(by: 5)
        counter.increment(by: 1) // value stays 5, but this is still an attempt
        counter.increment(by: 1) // same
        #expect(counter.value == 5)
        #expect(counter.attemptsMade() == 3)
    }
}
