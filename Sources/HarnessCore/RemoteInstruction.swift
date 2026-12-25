import Foundation

/// The outcome of submitting an instruction: originally the wire-protocol reply to a paired iPhone
/// (HarnessRemote, removed 2026-12-26), kept because `WorkspaceStore+InstructionSubmission.swift`'s
/// `acceptInstruction` — the shared entry point for every instruction, local chat included — already
/// returns it as its general result type.
public enum RemoteInstructionStatus: String, Codable, Equatable, Sendable {
    case accepted
    case queued
    case busy
    case unavailable
    case rejected
}

public struct RemoteInstructionDecision: Equatable, Sendable {
    public let status: RemoteInstructionStatus
    public let message: String

    public init(status: RemoteInstructionStatus, message: String) {
        self.status = status
        self.message = String(message.prefix(240))
    }
}
