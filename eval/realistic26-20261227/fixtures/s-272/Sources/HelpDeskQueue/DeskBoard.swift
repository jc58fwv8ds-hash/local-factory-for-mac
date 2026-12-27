public struct DeskBoard: Sendable {
    private var assignment: [String: Agent]
    public init(assignment: [String: Agent] = [:]) { self.assignment = assignment }

    public func assignedAgent(for deskID: String) -> Agent? { assignment[deskID] }
    public mutating func assign(deskID: String, to agent: Agent) { assignment[deskID] = agent }
    public mutating func clear(deskID: String) { assignment.removeValue(forKey: deskID) }

    // BUG: never mentions how many agents are waiting in the backlog for this desk.
    public func status(for deskID: String, backlog: EscalationBacklog) -> String {
        if let agent = assignment[deskID] { return "対応中（\(agent.id)）" }
        return "空き"
    }
}
