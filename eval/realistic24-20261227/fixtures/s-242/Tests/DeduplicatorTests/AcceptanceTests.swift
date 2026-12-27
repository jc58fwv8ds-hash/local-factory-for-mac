import Testing
@testable import Deduplicator

struct AcceptanceTests {
    @Test func anExactDuplicateOrderIdAndCustomerIdCollapsesToOne() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O1", customerId: "C1", amountCents: 100)
        ]
        #expect(Deduplicator.dedupe(orders).count == 1)
    }

    @Test func dedupeNeverGrowsTheList() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O2", customerId: "C2", amountCents: 200)
        ]
        #expect(Deduplicator.dedupe(orders).count <= 2)
    }

    @Test func firstOccurrenceOrderIsPreservedForDistinctOrders() {
        let orders = [
            Order(orderId: "O1", customerId: "C1", amountCents: 100),
            Order(orderId: "O2", customerId: "C2", amountCents: 200)
        ]
        #expect(Deduplicator.dedupe(orders).map { $0.orderId } == ["O1", "O2"])
    }
}
