import Foundation
@testable import HarnessCore
@testable import HarnessExecution
import Testing

struct LocalRepairReviewerTests {
    @Test func validReviewUsesOnlyOneSeparateRequest() async throws {
        let provider = ReviewProvider(output: #"{"sourceDigest":"digest","correctness":"pass","maintainability":"pass","explanation":"保存処理を確認しました"}"#)
        let review = try await reviewer(provider).review(input)
        #expect(review.permitsCompletion(for: "digest"))
        let requests = await provider.requests
        #expect(requests.count == 1)
        #expect(requests.first?.messages.map(\.role) == [.system, .user])
        #expect(requests.first?.maximumOutputTokens == 2_048)
        #expect(requests.first?.structuredOutput == .repairReview)
        let schema = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(InferenceJSONSchema(.repairReview))) as? [String: Any])
        #expect(Set(schema["required"] as? [String] ?? []) == Set(["sourceDigest", "correctness", "maintainability", "explanation"]))
        #expect(schema["additionalProperties"] as? Bool == false)
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(properties["correctness"]?["enum"] as? [String] == ["pass", "changesRequired", "insufficientEvidence"])
        let capturedRequest = try #require(requests.first)
        let payload = try #require(JSONSerialization.jsonObject(with: InferencePayloadEncoder.body(for: capturedRequest)) as? [String: Any])
        let transmittedSchema = try #require(payload["format"] as? [String: Any])
        #expect(transmittedSchema["required"] as? [String] == schema["required"] as? [String])
        #expect(transmittedSchema["additionalProperties"] as? Bool == false)
        let options = try #require(payload["options"] as? [String: Any])
        #expect(options["temperature"] as? Double == 0)
    }

    @Test(arguments: ["broken", "oversized", "unknown-verdict", "missing-field"])
    func invalidResponseIsRejectedWithoutRetry(mode: String) async {
        let output: String
        switch mode {
        case "oversized": output = String(repeating: "x", count: 16_385)
        case "unknown-verdict": output = #"{"sourceDigest":"digest","correctness":"maybe","maintainability":"pass","explanation":"理由"}"#
        case "missing-field": output = #"{"sourceDigest":"digest","correctness":"pass","maintainability":"pass"}"#
        default: output = "```json\nnot JSON\n```"
        }
        let provider = ReviewProvider(output: output)
        await #expect(throws: (any Error).self) { try await reviewer(provider).review(input) }
        #expect(await provider.requests.count == 1)
    }

    /// The time is moved by hand: in a full run the 30 ms deadline was often served more than a second late, because other
    /// tests held the threads, so a wall-clock limit judged the machine and not the reviewer (2026-12-23).
    @Test(.timeLimit(.minutes(1))) func timeoutDoesNotRetry() async {
        let provider = ReviewProvider(output: nil), clock = ManualClock()
        async let review = reviewer(provider, timeout: .milliseconds(30), clock: clock).review(input)
        var asked = provider.asked.makeAsyncIterator(), sleeping = clock.sleeping.makeAsyncIterator()
        var closed = provider.closed.makeAsyncIterator()
        await asked.next()
        #expect(await sleeping.next() == .milliseconds(30))
        clock.advance(by: .milliseconds(30))
        do {
            _ = try await review
            Issue.record("A silent stream must time out")
        } catch RepairReviewError.timeout {} catch { Issue.record("Unexpected error: \(error)") }
        // One deadline and one request: the review ended at its first timeout. The silent stream was closed.
        #expect(clock.deadlines == [.milliseconds(30)])
        #expect(await provider.requests.count == 1)
        await closed.next()
    }

    /// The clock the app uses ends a silent stream as well.
    @Test(.timeLimit(.minutes(1))) func timeoutEndsOnTheRealClock() async {
        let provider = ReviewProvider(output: nil)
        do {
            _ = try await LocalRepairReviewer(model: "fixture-reviewer", provider: provider, timeout: .milliseconds(30)).review(input)
            Issue.record("A silent stream must time out")
        } catch RepairReviewError.timeout {} catch { Issue.record("Unexpected error: \(error)") }
        #expect(await provider.requests.count <= 1)
    }

    private var input: RepairReviewInput {
        .init(request: "保存して", source: "let value = 1", sourceDigest: "digest", validationReference: "verified")
    }
    /// Its time stands still unless the test moves it, so an answer is never cut off by a slow machine.
    private func reviewer(_ provider: ReviewProvider, timeout: Duration = .seconds(2),
                          clock: any Clock<Duration> = ManualClock()) -> LocalRepairReviewer {
        .init(model: "fixture-reviewer", provider: provider, timeout: timeout, clock: clock)
    }
}

private actor ReviewProvider: ModelInferenceProvider {
    let output: String?
    var requests: [InferenceRequest] = []
    /// One element per request sent, and per stream the reader closed.
    nonisolated let asked: AsyncStream<Void>, closed: AsyncStream<Void>
    private let onAsk: AsyncStream<Void>.Continuation, onClose: AsyncStream<Void>.Continuation
    init(output: String?) {
        self.output = output
        (asked, onAsk) = AsyncStream.makeStream()
        (closed, onClose) = AsyncStream.makeStream()
    }
    func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
        requests.append(request)
        onAsk.yield()
        return AsyncThrowingStream { [onClose] continuation in
            continuation.onTermination = { _ in onClose.yield() }
            if let output {
                continuation.yield(output)
                continuation.finish()
            }
        }
    }
}

/// A clock whose time moves only when the test moves it.
private final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero
        func advanced(by duration: Duration) -> Self { .init(offset: offset + duration) }
        func duration(to other: Self) -> Duration { other.offset - offset }
        static func < (a: Self, b: Self) -> Bool { a.offset < b.offset }
    }
    private let lock = NSLock()
    private var current = Instant()
    private var sleepers: [(deadline: Instant, wake: AsyncStream<Never>.Continuation)] = []
    private var recorded: [Duration] = []
    /// One element, the deadline, per sleep that has begun.
    let sleeping: AsyncStream<Duration>
    private let onSleep: AsyncStream<Duration>.Continuation

    init() { (sleeping, onSleep) = AsyncStream.makeStream() }

    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }
    var deadlines: [Duration] { lock.withLock { recorded } }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let (stream, wake) = AsyncStream<Never>.makeStream()
        lock.withLock {
            recorded.append(deadline.offset)
            if deadline <= current { wake.finish() } else { sleepers.append((deadline, wake)) }
        }
        onSleep.yield(deadline.offset)
        for await _ in stream {}
        try Task.checkCancellation()
    }

    func advance(by duration: Duration) {
        lock.withLock {
            current = current.advanced(by: duration)
            sleepers.filter { $0.deadline <= current }.forEach { $0.wake.finish() }
            sleepers.removeAll { $0.deadline <= current }
        }
    }
}
