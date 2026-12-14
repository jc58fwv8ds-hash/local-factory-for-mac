import Foundation
import HarnessCore
import HarnessWire
import Observation

@MainActor
@Observable
final class RemoteControlStore {
    var connection: AgentRemoteConnection

    var isConnected: Bool { connection.state == .connected }

    private let wireLink: AgentWireLink
    @ObservationIgnored private var instructionHandler: ((String) -> RemoteInstructionDecision)?
    @ObservationIgnored private var approvalHandler: ((ComputerUseSession.Approval) -> Void)?

    init(connection: AgentRemoteConnection, wireLink: AgentWireLink) {
        self.connection = connection
        self.wireLink = wireLink
    }

    func configureInstructionHandler(
        _ handler: @escaping (String) -> RemoteInstructionDecision
    ) {
        instructionHandler = handler
    }

    func configureApprovalHandler(
        _ handler: @escaping (ComputerUseSession.Approval) -> Void
    ) {
        approvalHandler = handler
    }

    func sendProductionCommand(_ command: ProductionCommand) {
        wireLink.sendProductionCommand(command)
    }

}

protocol AgentWireLink {
    func sendProductionCommand(_ command: ProductionCommand)
    func sendReceipt(requestID: UUID, decision: RemoteInstructionDecision)
    var currentRequestID: UUID? { get }
}

enum ProductionCycleState: Equatable {
    case idle
    case planning
    case executing
    case reviewing
    case completed

    var displayName: String {
        switch self {
        case .idle: return "待機中"
        case .planning: return "計画中"
        case .executing: return "実行中"
        case .reviewing: return "レビュー中"
        case .completed: return "完了"
        }
    }
}
