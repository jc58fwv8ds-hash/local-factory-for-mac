public enum Priority: Sendable { case urgent, normal }

/// Agents waiting to take over a desk, per desk id. Within the same priority
/// tier, FIFO; `urgent` is always served before `normal` regardless of arrival
/// order.
public struct EscalationBacklog: Sendable {
    private var urgent: [String: [Agent]] = [:]
    private var normal: [String: [Agent]] = [:]

    public init() {}

    public mutating func waitFor(deskID: String, agent: Agent, priority: Priority) {
        switch priority {
        case .urgent: urgent[deskID, default: []].append(agent)
        case .normal: normal[deskID, default: []].append(agent)
        }
    }

    public func waitCount(for deskID: String) -> Int {
        (urgent[deskID]?.count ?? 0) + (normal[deskID]?.count ?? 0)
    }

    public func nextInLine(for deskID: String) -> Agent? {
        urgent[deskID]?.first ?? normal[deskID]?.first
    }

    @discardableResult
    public mutating func popNext(for deskID: String) -> Agent? {
        if var list = urgent[deskID], !list.isEmpty {
            let next = list.removeFirst()
            urgent[deskID] = list
            return next
        }
        if var list = normal[deskID], !list.isEmpty {
            let next = list.removeFirst()
            normal[deskID] = list
            return next
        }
        return nil
    }
}
