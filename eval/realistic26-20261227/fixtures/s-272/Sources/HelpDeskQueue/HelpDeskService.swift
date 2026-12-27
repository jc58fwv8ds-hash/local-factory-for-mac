public struct HelpDeskService: Sendable {
    public private(set) var board: DeskBoard
    public private(set) var backlog: EscalationBacklog

    public init(board: DeskBoard, backlog: EscalationBacklog) {
        self.board = board
        self.backlog = backlog
    }

    public mutating func requestEscalation(deskID: String, agent: Agent, priority: Priority) {
        backlog.waitFor(deskID: deskID, agent: agent, priority: priority)
    }

    // BUG: when a ticket is closed, agents waiting in the backlog are ignored --
    // the desk always goes back to "空き" even if someone (urgent or normal) is waiting.
    public mutating func closeTicket(deskID: String) {
        board.clear(deskID: deskID)
    }
}
