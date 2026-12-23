import Darwin
import Foundation

/// Room for the simulator, before the test's own time starts to run (2026-12-23). For about 4 minutes after an answer (257 s
/// measured) the model server keeps its whole model locked in memory, 30.6 of 32 GB, and all else shares what is left: a
/// check that takes 32–43 s then took 194 s, and one was cut off at the 180 s of the test, which costs a second try or ends
/// the run. The lock ends by itself, so it is waited for as a step of its own. That can take longer in all (297 s measured),
/// but the test then runs at its usual speed and is not cut off.
struct MemoryRoom: Sendable {
    struct Reading: Equatable, Sendable { var physical: UInt64, locked: UInt64 }

    /// What a simulator with an app under test and `xcodebuild` need beside it; half of the memory on a small Mac.
    var needed: UInt64 = 8 << 30
    /// Longer than the server keeps it. When it stays locked (someone goes on asking the model), the test starts all the same.
    var limit: Duration = .seconds(300)
    var step: Duration = .seconds(2)
    var read: @Sendable () async -> Reading? = { MemoryRoom.system() }

    /// How long it waited; nil when there was room at once.
    func wait() async throws -> Duration? {
        var waited = Duration.zero
        while waited < limit, let now = await read(), !hasRoom(now) {
            try await Task.sleep(for: step)
            waited += step
        }
        return waited == .zero ? nil : waited
    }

    func hasRoom(_ now: Reading) -> Bool {
        now.physical < now.locked || now.physical - now.locked >= min(needed, now.physical / 2)
    }

    /// Locked is what the system can neither compress nor write out ("wired"); all else makes way by itself.
    static func system() -> Reading? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Reading(physical: ProcessInfo.processInfo.physicalMemory, locked: UInt64(info.wire_count) * UInt64(getpagesize()))
    }
}
