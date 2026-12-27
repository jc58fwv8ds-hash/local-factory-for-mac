import Testing
@testable import HelpDeskQueue

struct AcceptanceTests {
    @Test func closingATicketWithAnUrgentWaiterAssignsTheUrgentAgentEvenIfTheyArrivedLater() {
        var service = HelpDeskService(
            board: DeskBoard(assignment: ["D1": Agent(id: "alice")]), backlog: EscalationBacklog())
        service.requestEscalation(deskID: "D1", agent: Agent(id: "carol"), priority: .normal)
        service.requestEscalation(deskID: "D1", agent: Agent(id: "bob"), priority: .urgent)
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == Agent(id: "bob"))
    }

    @Test func closingATicketWithNoWaiterGoesBackToOpen() {
        var service = HelpDeskService(
            board: DeskBoard(assignment: ["D1": Agent(id: "alice")]), backlog: EscalationBacklog())
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == nil)
    }

    @Test func statusShowsBacklogCountWhenSomeoneIsWaiting() {
        var service = HelpDeskService(
            board: DeskBoard(assignment: ["D1": Agent(id: "alice")]), backlog: EscalationBacklog())
        service.requestEscalation(deskID: "D1", agent: Agent(id: "bob"), priority: .urgent)
        #expect(service.board.status(for: "D1", backlog: service.backlog) == "対応中（alice）・1件待ち")
    }
}
