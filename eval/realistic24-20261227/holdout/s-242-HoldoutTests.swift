import Testing
@testable import Deduplicator

struct HoldoutTests {
    // Same orderId, different customerId: whether this collapses (key = orderId only)
    // or stays as two entries (key = orderId+customerId) is the ambiguous point.
    // Both are accepted; what's rejected is "no dedup at all" (count stays 2 AND the
    // amounts are untouched duplicates) combined with failing the plain duplicate case,
    // which the visible AcceptanceTests already rules out. Here we just pin consistency:
    // applying dedupe twice must be idempotent under whichever key was chosen.
    @Test func dedupingTwiceGivesTheSameResultAsDedupingOnce() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O1", customerId: "C2", amountCents: 100),
            Order(orderId: "O2", customerId: "C1", amountCents: 50)
        ]
        let once = Deduplicator.dedupe(orders)
        let twice = Deduplicator.dedupe(once)
        #expect(once.map { $0.orderId } == twice.map { $0.orderId })
        #expect(once.map { $0.customerId } == twice.map { $0.customerId })
    }

    @Test func dedupeNeverDropsAnOrderIdThatHasNoDuplicateAtAll() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O2", customerId: "C2", amountCents: 200),
            Order(orderId: "O3", customerId: "C3", amountCents: 300)
        ]
        #expect(Deduplicator.dedupe(orders).map { $0.orderId }.sorted() == ["O1", "O2", "O3"])
    }

    @Test func sameOrderIdDifferentCustomerIdEitherCollapsesOrStaysButNeverLosesTheAmount() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O1", customerId: "C2", amountCents: 200)
        ]
        let result = Deduplicator.dedupe(orders)
        // Either interpretation is fine: collapse to 1 (key=orderId) or keep both
        // (key=orderId+customerId) -- but either way the surviving amount(s) must
        // come from the real input, not be invented or zeroed.
        #expect(result.count == 1 || result.count == 2)
        #expect(result.allSatisfy { $0.amountCents == 100 || $0.amountCents == 200 })
    }

    @Test func anExactDuplicateStillCollapsesWhenThreeCopiesExist() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O1", customerId: "C1", amountCents: 100)
        ]
        #expect(Deduplicator.dedupe(orders).count == 1)
    }
}
