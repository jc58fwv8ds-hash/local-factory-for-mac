import Testing
@testable import CappedCounter

struct HoldoutTests {
    @Test func attemptsMadeStartsAtZero() {
        #expect(CappedCounter(maxValue: 10).attemptsMade() == 0)
    }

    @Test func attemptsMadeCountsCallsThatStayUnderTheCapToo() {
        let counter = CappedCounter(maxValue: 100)
        counter.increment(by: 1)
        counter.increment(by: 1)
        #expect(counter.attemptsMade() == 2)
        #expect(counter.value == 2)
    }

    @Test func aSingleIncrementLargerThanMaxValueIsClampedExactlyToMaxValue() {
        let counter = CappedCounter(maxValue: 5)
        counter.increment(by: 999)
        #expect(counter.value == 5)
        #expect(counter.attemptsMade() == 1)
    }

    @Test func manyAttemptsAfterTheCapAllCountIndividually() {
        let counter = CappedCounter(maxValue: 3)
        for _ in 0..<10 {
            counter.increment(by: 1)
        }
        #expect(counter.value == 3)
        #expect(counter.attemptsMade() == 10)
    }
}
