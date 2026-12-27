public struct AgentDirectory: Sendable {
    public private(set) var agents: [Agent]
    public init(agents: [Agent]) { self.agents = agents }
    public func contains(_ agent: Agent) -> Bool { agents.contains(agent) }
}
