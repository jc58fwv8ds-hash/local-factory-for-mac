import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-23: a check of 32–39 s took 194 s right after the model had answered, because the model still held 30.6 of 32 GB.
@Suite struct MemoryRoomTests {
    private func gigabytes(_ count: Double) -> UInt64 { UInt64(count * Double(1 << 30)) }
    private func hasRoom(_ physical: Double, locked: Double) -> Bool {
        MemoryRoom().hasRoom(.init(physical: gigabytes(physical), locked: gigabytes(locked)))
    }

    @Test func theMeasuredStatesAreToldApart() {
        #expect(!hasRoom(32, locked: 30.6))
        #expect(hasRoom(32, locked: 3.9))
        #expect(!hasRoom(32, locked: 25))
        #expect(hasRoom(32, locked: 24))
    }

    /// 8 GB in all can never have 8 GB free.
    @Test func aSmallMacIsNotWaitedForInVain() {
        #expect(hasRoom(8, locked: 3))
        #expect(!hasRoom(8, locked: 5))
    }

    @Test func withRoomNothingIsWaitedFor() async throws {
        let room = MemoryRoom(step: .seconds(60)) { .init(physical: 32 << 30, locked: 3 << 30) }
        #expect(try await room.wait() == nil)
        #expect(try await MemoryRoom(step: .seconds(60), read: { nil }).wait() == nil)
    }

    /// Someone goes on asking the model: the test is not put off for ever.
    @Test func afterTheLimitItStartsAllTheSame() async throws {
        let room = MemoryRoom(limit: .milliseconds(20), step: .milliseconds(5)) { .init(physical: 32 << 30, locked: 31 << 30) }
        #expect(try await room.wait() == .milliseconds(20))
    }

    @Test func stoppedByTheUserItStopsWaiting() async throws {
        let room = MemoryRoom(step: .seconds(60)) { .init(physical: 32 << 30, locked: 31 << 30) }
        let run = Task { try await room.wait() }
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
    }

    @Test func thisMacCanBeRead() throws {
        let now = try #require(MemoryRoom.system())
        #expect(now.locked > 0 && now.locked < now.physical)
    }
}
