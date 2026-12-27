import Testing
@testable import TicketQueue

struct HoldoutTests {
    @Test func higherPriorityTicketIsDequeuedFirstEvenIfEnqueuedLater() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "low", priority: 3)))
        #expect(queue.enqueue(Ticket(id: 2, title: "high", priority: 1)))
        #expect(queue.dequeueNext()?.id == 2)
        #expect(queue.dequeueNext()?.id == 1)
    }

    @Test func tiesAtTheSamePriorityStillPreserveFIFOAmongThreeTickets() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "a", priority: 2)))
        #expect(queue.enqueue(Ticket(id: 2, title: "b", priority: 1)))
        #expect(queue.enqueue(Ticket(id: 3, title: "c", priority: 2)))
        #expect(queue.dequeueNext()?.id == 2)
        #expect(queue.dequeueNext()?.id == 1)
        #expect(queue.dequeueNext()?.id == 3)
    }

    @Test func countByPriorityCountsOnlyThatPriorityAndIgnoresRejectedTickets() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "a", priority: 1)))
        #expect(queue.enqueue(Ticket(id: 2, title: "b", priority: 1)))
        #expect(queue.enqueue(Ticket(id: 3, title: "c", priority: 2)))
        #expect(!queue.enqueue(Ticket(id: 4, title: "d", priority: 9)))
        #expect(queue.countByPriority(1) == 2)
        #expect(queue.countByPriority(2) == 1)
        #expect(queue.countByPriority(9) == 0)
    }
}
