import Testing
@testable import TicketQueue

struct AcceptanceTests {
    @Test func invalidLowPriorityIsRejected() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "a", priority: 0)) == false)
        #expect(queue.count == 0)
    }

    @Test func invalidHighPriorityIsRejected() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "a", priority: 4)) == false)
        #expect(queue.count == 0)
    }

    @Test func sameValidPriorityDequeuesInFIFOOrder() {
        let queue = TicketQueue()
        #expect(queue.enqueue(Ticket(id: 1, title: "first", priority: 2)))
        #expect(queue.enqueue(Ticket(id: 2, title: "second", priority: 2)))
        #expect(queue.dequeueNext()?.id == 1)
        #expect(queue.dequeueNext()?.id == 2)
    }
}
