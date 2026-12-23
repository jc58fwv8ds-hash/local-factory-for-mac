import Foundation
@testable import HarnessCore
import Network
import Testing
@testable import HarnessApp

/// Requests that meet at the model's server (2026-12-23): an AUTOPILOT run ended because the next request waited for the
/// connection of the one before, which llama-server closes as soon as its answer is written.
@Suite(.serialized)
struct ModelConnectionTests {
    @Test(.timeLimit(.minutes(1))) func aRequestMadeWhileAnotherIsAnsweredIsNotLost() async throws {
        let server = try await StubModelServer()
        defer { server.stop() }
        for round in 1...5 {
            let ahead = Task { try await Self.answer(from: server) }
            #expect(await server.waits(until: { $0.requests == round * 2 - 1 }))
            let next = Task { try await Self.answer(from: server) }
            // It is under way, on a connection of its own or waiting for the one in use, when the first answer ends.
            try await Task.sleep(for: .milliseconds(100))
            server.endAnswers()
            #expect(try await ahead.value == "はい")
            #expect(await server.waits(until: { $0.requests == round * 2 }))
            server.endAnswers()
            #expect(try await next.value == "はい")
        }
        #expect(server.state.connections == 10)
    }

    @Test(.timeLimit(.minutes(1))) func anAnswerNobodyReadsAnyMoreIsStoppedAtTheServer() async throws {
        let server = try await StubModelServer()
        defer { server.stop() }
        for try await _ in Self.events(from: server) { break }
        #expect(await server.waits(until: { $0.closedByClient == 1 }))
    }

    @Test func aServerThatIsNotThereIsNamed() async {
        let request = URLRequest(url: URL(string: "http://127.0.0.1:1/v1/chat/completions")!)
        await #expect(throws: InferenceError.self) {
            for try await _ in LocalInferenceService.events(sending: request, runtime: .backburner) {}
        }
    }

    /// The read-ahead of a changed file needs the reading, not the answer.
    @MainActor
    @Test(.timeLimit(.minutes(1))) func theReadAheadEndsAtItsFirstToken() async throws {
        let provider = EndlessAnswer()
        let session = FileChangeSession(
            rootPath: "/fixture", model: ModelSelection(identifier: "fixture", displayName: "Fixture", runtime: .backburner),
            editor: ProjectFileEditor(), gitCheckpointProvider: GitCheckpointService(), inferenceProvider: provider,
            validationProvider: LocalProjectValidationService(), onGenerationEvent: { _ in })
        session.appliedChange = AppliedFileChange(
            proposal: FileChangeProposal(relativePath: "A.swift", originalContent: "let a = 1", proposedContent: "let a = 2",
                                         diffLines: [], summary: FileChangeSummary(addedLineCount: 1, removedLineCount: 1)), checkpoint: nil)
        session.readAheadNextEdit()
        while await !provider.stopped { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.asked.first?.messages.last?.content.contains("let a = 2") == true)
    }

    private static func events(from server: StubModelServer) -> AsyncThrowingStream<String, Error> {
        var request = URLRequest(url: server.url)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        return LocalInferenceService.events(sending: request, runtime: .backburner)
    }

    private static func answer(from server: StubModelServer) async throws -> String {
        var text = ""
        for try await piece in events(from: server) { text += piece }
        return text
    }
}

/// Answers the way llama-server was measured to: a streamed answer under 「Keep-Alive」, and the connection closed right
/// after the answer ends, without taking another request on it. Answers stay open until `endAnswers()`.
private final class StubModelServer: @unchecked Sendable {
    struct State { var connections = 0, requests = 0, closedByClient = 0 }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "test.model.server")
    private var open: [NWConnection] = []
    private var ended: Set<ObjectIdentifier> = []
    private var current = State()

    var state: State { queue.sync { current } }
    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/v1/chat/completions")! }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] in self?.take($0) }
        let ready = AsyncStream<Void> { continuation in
            listener.stateUpdateHandler = { if case .ready = $0 { continuation.finish() } }
            listener.start(queue: queue)
        }
        for await _ in ready {}
    }

    func stop() { listener.cancel() }

    func waits(until condition: (State) -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition(state) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    func endAnswers() {
        queue.sync {
            for connection in open {
                connection.send(content: Self.chunk("data: [DONE]\n\n") + Data("0\r\n\r\n".utf8), completion: .contentProcessed { _ in
                    // The client has seen the end of the answer, not yet the end of the connection.
                    self.queue.asyncAfter(deadline: .now() + .milliseconds(2)) { connection.cancel() }
                })
                ended.insert(ObjectIdentifier(connection))
            }
            open = []
        }
    }

    private func take(_ connection: NWConnection) {
        current.connections += 1
        ended.remove(ObjectIdentifier(connection))   // an address used before may come again
        connection.start(queue: queue)
        listen(connection)
    }

    private func listen(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, !ended.contains(ObjectIdentifier(connection)) else { return }
            // Its header and its two bytes of body come together or apart: the header counts.
            if let data, String(decoding: data, as: UTF8.self).contains("POST ") {
                current.requests += 1
                open.append(connection)
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nKeep-Alive: timeout=5, max=100\r\nTransfer-Encoding: chunked\r\n\r\n"
                connection.send(content: Data(head.utf8) + Self.chunk("data: {\"choices\":[{\"delta\":{\"content\":\"はい\"}}]}\n\n"),
                                completion: .contentProcessed { _ in })
            }
            if isComplete || error != nil {
                if let index = open.firstIndex(where: { $0 === connection }) {
                    open.remove(at: index)
                    current.closedByClient += 1
                }
                connection.cancel()
            } else {
                listen(connection)
            }
        }
    }

    private static func chunk(_ text: String) -> Data {
        let body = Data(text.utf8)
        return Data("\(String(body.count, radix: 16))\r\n".utf8) + body + Data("\r\n".utf8)
    }
}

/// Goes on answering until nobody reads.
private actor EndlessAnswer: ModelInferenceProvider {
    private(set) var asked: [InferenceRequest] = []
    private(set) var stopped = false

    func events(for request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
        asked.append(request)
        return AsyncThrowingStream { continuation in
            let writing = Task { while !Task.isCancelled { continuation.yield("x"); try? await Task.sleep(for: .milliseconds(5)) } }
            continuation.onTermination = { _ in
                writing.cancel()
                Task { await self.end() }
            }
        }
    }

    private func end() { stopped = true }
}
