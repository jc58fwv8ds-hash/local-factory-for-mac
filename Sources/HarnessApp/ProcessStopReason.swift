import Foundation

/// What the OS can say, generically, about why a process this App started is no longer running — its own exit code
/// or the signal that ended it. Used once a health check already found the server gone, to say more than "it
/// stopped" when there is something real to say (2026-12-26, chappy review: a recovery notice that only restates
/// what happened, never why, falls short of the explanation the user was asked to be given).
enum ProcessStopReason {
    static func of(_ process: Process?) -> String? {
        guard let process, !process.isRunning else { return nil }
        switch process.terminationReason {
        case .exit: return "終了コード\(process.terminationStatus)で終了していました"
        case .uncaughtSignal: return "シグナル\(process.terminationStatus)で終了していました"
        @unknown default: return nil
        }
    }
}
