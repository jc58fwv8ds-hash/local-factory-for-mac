import Foundation
import HarnessCore
import HarnessWire
import Network

/// Connection states for the unified remote connection.
enum AgentRemoteConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case pairing
}

/// Delegate protocol for notifying AgentStore / RemoteControlStore compatibility layer.
protocol AgentRemoteConnectionDelegate: AnyObject {
    func remoteConnection(_ connection: AgentRemoteConnection, didReceiveOp op: AgentOp)
    func remoteConnection(_ connection: AgentRemoteConnection, didReceiveProjectRequest text: String)
    func remoteConnection(_ connection: AgentRemoteConnection, didReceiveAttachment text: String)
    func remoteConnection(_ connection: AgentRemoteConnection, didReceiveApproval approvalID: String, decision: String?)
    func remoteConnection(_ connection: AgentRemoteConnection, didRequestProjectList selectedID: UUID?)
    func remoteConnection(_ connection: AgentRemoteConnection, didRequestModelManagement activeModel: String?)
    func remoteConnection(_ connection: AgentRemoteConnection, didRequestArtifactCards projectID: UUID?)
    func remoteConnectionDidStateChange(_ connection: AgentRemoteConnection, to state: AgentRemoteConnectionState)
}

/// Wraps an NWConnection for send/receive, absorbing the old RemotePeerTransport role. Owns only the byte-level
/// transport (start/send/receive/cancel); everything AgentWire-shaped (commands, events, attachments) lives on
/// `AgentRemoteConnection`, which is the only thing that constructs or calls this type.
final class RemotePeerTransport {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private var buffer = Data()
    private var onLine: ((Data) -> Void)?
    private var closed = false

    init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    var underlyingConnection: NWConnection { connection }

    func start(stateHandler: @escaping @Sendable (NWConnection.State) -> Void, lineHandler: @escaping (Data) -> Void) {
        onLine = lineHandler
        connection.stateUpdateHandler = stateHandler
        connection.start(queue: queue)
    }

    func send(_ data: Data) {
        guard !closed else { return }
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            while let end = self.buffer.firstIndex(of: 0x0A) {
                let line = self.buffer[self.buffer.startIndex..<end]
                self.buffer.removeSubrange(self.buffer.startIndex...end)
                self.onLine?(Data(line))
            }
            if self.buffer.count > AgentWire.maximumLine || complete || error != nil {
                self.closed = true
                return
            }
            self.receive()
        }
    }

    func cancel() {
        closed = true
        connection.cancel()
    }
}

/// One device's connection to the agent (AgentRemoteLink): JSON lines both ways (AgentWire).
/// A pairing connection exchanges public keys and waits for the user's decision on the Mac; a paired connection
/// (already proven by TLS with the device key) passes the device's ops to the agent and sends every new entry back.
@MainActor
final class AgentRemoteConnection {
    let isPairing: Bool
    let link: AgentRemoteLink
    let transport: RemotePeerTransport
    private var activeTransport: RemotePeerTransport
    private let agent: AgentStore
    private weak var workspace: WorkspaceStore?
    private weak var modelManager: ModelManagerStore?
    private let queue: DispatchQueue
    private var buffer = Data()
    private var listener: UUID?
    private(set) var state: AgentRemoteConnectionState = .disconnected
    private var closed = false
    weak var delegate: AgentRemoteConnectionDelegate?

    private var lastProjectID: UUID?
    private var lastProjectMessageCount: Int?
    private var lastProjectStreaming: String?
    private var lastProjectGenerating: Bool?
    private var lastProjectPhase: String?
    private var lastProjectArtifacts: [AgentWire.ArtifactCard]?
    var underlyingConnection: NWConnection { activeTransport.underlyingConnection }

    init(
        connection: NWConnection, isPairing: Bool, link: AgentRemoteLink, agent: AgentStore,
        workspace: WorkspaceStore?, modelManager: ModelManagerStore?, queue: DispatchQueue
    ) {
        self.isPairing = isPairing
        self.link = link
        self.transport = RemotePeerTransport(connection: connection, queue: queue)
        self.activeTransport = self.transport
        self.agent = agent
        self.workspace = workspace
        self.modelManager = modelManager
        self.queue = queue
    }

    /// WorkspaceStore cannot pass `self` into this connection's init while its own stored properties
    /// (including the one holding this connection) are still being assigned, so it passes `workspace: nil`
    /// at construction and attaches itself here once its own init has finished setting every property.
    func attachWorkspace(_ workspace: WorkspaceStore) {
        self.workspace = workspace
    }

    // MARK: - Connect / Disconnect

    func disconnect() {
        closed = true
        if let listener { agent.stopListening(listener) }
        activeTransport.cancel()
        if activeTransport !== transport { transport.cancel() }
        link.ended(self)
        setState(.disconnected)
    }

    private func setState(_ newState: AgentRemoteConnectionState) {
        state = newState
        delegate?.remoteConnectionDidStateChange(self, to: newState)
    }

    // MARK: - Lifecycle

    func start() {
        setState(isPairing ? .pairing : .connecting)
        activeTransport.start(
            stateHandler: { [weak self] nwState in
                Task { @MainActor in
                    guard let self else { return }
                    switch nwState {
                    case .ready: self.ready()
                    case .failed(let error): AgentRemoteConnection.log("切れた: \(error)"); self.close()
                    case .cancelled: self.close()
                    default: break
                    }
                }
            },
            lineHandler: { [weak self] line in
                Task { @MainActor in
                    guard let self else { return }
                    await self.handle(line)
                }
            }
        )
        activeTransport.receive()
    }

    func close() {
        guard !closed else { return }
        closed = true
        if let listener { agent.stopListening(listener) }
        activeTransport.cancel()
        if activeTransport !== transport { transport.cancel() }
        link.ended(self)
        setState(.disconnected)
    }

    private func ready() {
        Self.log(isPairing ? "ペアリングの接続" : "つながった")
        if !isPairing {
            Task.detached {
                let model = await AgentStore.agentModel
                let request = InferenceRequest(runtime: model.runtime, modelIdentifier: model.identifier, messages: [])
                guard let target = ModelRuntimes.target(for: request),
                      let lease = try? await ModelRuntimes.shared.acquire(target) else { return }
                try? await ModelRuntimes.Backburner().start(model: target.model)
                await ModelRuntimes.shared.release(lease)
            }
            send(AgentWire.Event(kind: .history, entries: Array(agent.entries.suffix(60))))
            sendState()
            sendCapabilities()
            listener = agent.listen { [weak self] entry in
                self?.send(AgentWire.Event(kind: .entry, entries: [entry]))
                self?.sendState()
            }
            sendProjectHistory(force: true)
            sendProjectState(force: true)
            sendProjectList(force: true)
            observeProjectLibrary()
            observeProjectGeneration()
        }
        setState(.connected)
        activeTransport.receive()
    }

    // MARK: - Event Dispatch

    private func handle(_ line: Data) async {
        guard let command = try? AgentWire.decode(AgentWire.Command.self, from: line) else {
            send(AgentWire.Event(kind: .receipt, text: "読めない命令でした")); return
        }
        if isPairing {
            await pair(command)
        } else if command.kind == .attachment {
            handleAttachment(command)
        } else if command.target == .project {
            handleProject(command)
        } else if command.target == .projectList {
            handleProjectList(command)
        } else if let op = command.op {
            delegate?.remoteConnection(self, didReceiveOp: op)
            send(AgentWire.Event(kind: .receipt, text: agent.handle(op)))
            sendState()
        } else if command.kind == .history {
            send(AgentWire.Event(kind: .history, entries: Array(agent.entries.suffix(60))))
        }
    }

    // MARK: - Capabilities

    private func sendCapabilities() {
        send(AgentWire.Event(kind: .capabilities, attachmentKinds: [.image, .document, .voice]))
    }

    // MARK: - Attachment Dispatch

    private func handleAttachment(_ command: AgentWire.Command) {
        // 2026-12-14: AgentRemoteLink+Attachments.swift's own send/receive machinery (AgentWireEvent.newCase,
        // sendEvent/receiveEvents) doesn't exist anywhere else in the codebase — it's a separate, never-finished
        // draft, not something this connection can forward into. Until attachment storage has a real design,
        // just acknowledge receipt through the delegate hook that already exists for this purpose.
        delegate?.remoteConnection(self, didReceiveAttachment: command.text ?? "attachment")
        send(AgentWire.Event(kind: .receipt, target: .project, text: "添付を受け取りました"))
    }

    private func handleProject(_ command: AgentWire.Command) {
        guard let workspace else {
            send(AgentWire.Event(kind: .receipt, target: .project, text: "この Mac はプロジェクトの会話に対応していません"))
            return
        }
        switch command.kind {
        case .request:
            guard let text = command.text else { return }
            delegate?.remoteConnection(self, didReceiveProjectRequest: text)
            let decision = workspace.acceptRemoteInstruction(text)
            send(AgentWire.Event(kind: .receipt, target: .project, text: decision.message))
            sendProjectState()
        case .interrupt:
            workspace.stopGeneration()
            send(AgentWire.Event(kind: .receipt, target: .project, text: "止めました"))
        case .history:
            sendProjectHistory(force: true)
        case .pair, .approve:
            break
        case .projectList:
            sendProjectList(force: true)
        case .attachment:
            handleAttachment(command)
        case .modelManagement:
            handleModelManagement(command)
        case .approval:
            handleApproval(command)
        case .artifactCard:
            sendProjectArtifacts(force: true)
        case .projectSelect:
            agent.applyProjectSelect(command)
        case .projectListResponse:
            break
        }
    }

    private func handleProjectList(_ command: AgentWire.Command) {
        let records = workspace?.library.records ?? []
        let selectedID = workspace?.library.selectedRecord?.id
        delegate?.remoteConnection(self, didRequestProjectList: selectedID)
        send(AgentWire.Event(
            kind: .projectList, target: .projectList,
            projects: records.map {
                AgentWire.ProjectSummary(id: $0.project.id, name: $0.project.name, messageCount: $0.project.conversation.count)
            },
            selectedProjectID: selectedID
        ))
    }

    private func handleModelManagement(_ command: AgentWire.Command) {
        // 2026-12-14: the list of installed models lives on ModelManagerStore (already held by this connection),
        // not on ModelRuntimes (which only leases/starts runtime backends, not an installed-model inventory).
        let models = (modelManager?.inventory.models ?? []).map {
            AgentWire.ModelInfo(identifier: $0.identifier, displayName: $0.displayName, runtime: $0.runtime.rawValue)
        }
        let active = AgentStore.agentModel.identifier
        delegate?.remoteConnection(self, didRequestModelManagement: active)
        send(AgentWire.Event(kind: .modelManagement, target: .projectList, models: models, activeModel: active))
    }

    private func handleApproval(_ command: AgentWire.Command) {
        guard let approvalID = command.approvalID else { return }
        if let decision = command.text {
            agent.resolveApproval(id: approvalID, allowed: decision == "approve")
            delegate?.remoteConnection(self, didReceiveApproval: approvalID.uuidString, decision: decision)
        } else {
            delegate?.remoteConnection(self, didReceiveApproval: approvalID.uuidString, decision: nil)
        }
        sendState()
    }

    // MARK: - Project State

    private func sendProjectHistory(force: Bool = false) {
        guard let workspace else { return }
        let record = workspace.library.selectedRecord
        let messages = record?.project.conversation ?? []
        guard force || record?.id != lastProjectID || messages.count != lastProjectMessageCount else { return }
        lastProjectID = record?.id
        lastProjectMessageCount = messages.count
        send(AgentWire.Event(
            kind: .history, target: .project, messages: messages, projectID: record?.id, projectName: record?.project.name
        ))
    }

    private func sendProjectState(force: Bool = false) {
        guard let workspace else { return }
        let record = workspace.library.selectedRecord
        let generating = workspace.isGenerating && workspace.generationProjectID == record?.id
        let streaming = generating ? workspace.streamingResponse : nil
        let phase = generating ? String(describing: workspace.generationPhase) : nil
        guard force || generating != lastProjectGenerating || streaming != lastProjectStreaming
            || phase != lastProjectPhase else { return }
        lastProjectGenerating = generating
        lastProjectStreaming = streaming
        lastProjectPhase = phase
        send(AgentWire.Event(
            kind: .state, target: .project, text: streaming, projectID: record?.id, projectName: record?.project.name,
            running: generating, phase: phase
        ))
    }

    private func sendProjectList(force: Bool = false) {
        guard let workspace else { return }
        let records = workspace.library.records
        let selectedID = workspace.library.selectedRecord?.id
        send(AgentWire.Event(
            kind: .projectList, target: .projectList,
            projects: records.map {
                AgentWire.ProjectSummary(id: $0.project.id, name: $0.project.name, messageCount: $0.project.conversation.count)
            },
            selectedProjectID: selectedID
        ))
    }

    func sendProjectListRequest() {
        send(AgentWire.Event(kind: .projectListRequest, target: .projectList))
    }

    func sendProjectSelectRequest(projectID: UUID) {
        send(AgentWire.Event(
            kind: .projectSelectRequest, target: .projectList,
            selectedProjectID: projectID
        ))
    }

    func sendProjectSelectResponse(projectID: UUID) {
        send(AgentWire.Event(
            kind: .projectSelectResponse, target: .projectList,
            selectedProjectID: projectID
        ))
    }

    private func sendProjectArtifacts(force: Bool = false) {
        guard let workspace else { return }
        let record = workspace.library.selectedRecord
        // 2026-12-14: HarnessProject has no `artifacts` property — the app's only artifact-card storage is
        // AgentStore's own global `artifactCards` (not yet scoped per project), so that's the real source here.
        let artifacts = agent.artifactCards.map {
            AgentWire.ArtifactCard(id: $0.id, kind: $0.kind.rawValue, title: $0.title, url: $0.filePath)
        }
        guard force || artifacts != lastProjectArtifacts else { return }
        lastProjectArtifacts = artifacts
        send(AgentWire.Event(kind: .artifactCard, target: .project, projectID: record?.id, artifacts: artifacts))
    }

    // MARK: - Observation

    private func observeProjectLibrary() {
        guard let workspace, !closed else { return }
        withObservationTracking {
            _ = workspace.library
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                self.sendProjectHistory()
                self.sendProjectState()
                self.observeProjectLibrary()
            }
        }
    }

    private func observeProjectGeneration() {
        guard let workspace, !closed else { return }
        withObservationTracking {
            _ = workspace.streamingResponse
            _ = workspace.generationPhase
            _ = workspace.generationProjectID
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                self.sendProjectState()
                self.observeProjectGeneration()
            }
        }
    }

    // MARK: - Pairing

    private func pair(_ command: AgentWire.Command) async {
        guard command.kind == .pair, let devicePublicKey = command.publicKey else { close(); return }
        let pairing = AgentPairing()
        guard let result = try? pairing.complete(peerPublicKey: devicePublicKey, macKey: pairing.publicKey, deviceKey: devicePublicKey) else {
            close(); return
        }
        send(AgentWire.Event(kind: .receipt, text: "Mac に出ている 6 桁と同じか確かめてください", publicKey: pairing.publicKey))
        if let id = await link.pair(deviceName: command.deviceName ?? "iPhone", result: result) {
            send(AgentWire.Event(kind: .paired, text: "つなぎました", deviceID: id))
        } else {
            send(AgentWire.Event(kind: .receipt, text: "Mac で断られたか、時間切れです"))
        }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in Task { @MainActor in self?.close() } }
    }

    // MARK: - Send

    /// A plain text notice pushed to the device outside the project/agent/projectList request-response flow
    /// (currently: production — image/video generation — results). See `AgentRemoteLink.broadcast`.
    func sendProductionNotice(_ text: String) {
        send(AgentWire.Event(kind: .receipt, target: .project, text: text))
    }

    private func sendState() {
        send(AgentWire.Event(kind: .state, running: agent.isRunning, approvalID: agent.pendingApproval?.id, expectedEnd: agent.expectedEnd))
    }

    private func send(_ event: AgentWire.Event) {
        guard !closed, let data = try? AgentWire.line(event) else { return }
        activeTransport.send(data)
    }

    nonisolated static func log(_ line: String) {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Harness/agent-remote.log")
        let stamped = ISO8601DateFormatter().string(from: Date()) + " " + line + "\n"
        if let handle = try? FileHandle(forWritingTo: file) { handle.seekToEndOfFile(); handle.write(Data(stamped.utf8)); try? handle.close() }
        else { try? stamped.write(to: file, atomically: true, encoding: .utf8) }
    }
}
