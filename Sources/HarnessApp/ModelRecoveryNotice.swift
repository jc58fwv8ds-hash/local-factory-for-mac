import Foundation

/// A chat-worthy line that a local model server went away and came back on its own, consumed once by the next request
/// that finds it (2026-12-25, real-use test ④4a: the relay died and `serve.sh`'s stand-in restarted it in about 3
/// seconds, and nothing was ever said — the next normal "…を作りました。" gave no sign anything had happened).
actor ModelRecoveryNotice {
    static let shared = ModelRecoveryNotice()
    private var pending: String?

    /// Recorded only when nothing is already waiting to be told: one incident, one line, not one per request that
    /// happens to see it. `reason` is whatever the OS could say about why the earlier process ended (its own exit
    /// code or signal); nil says so plainly rather than a line that reads like the cause was looked into and found
    /// to be ordinary (2026-12-26, chappy review: 「何が起きたか」だけで「なぜ」が無い).
    func record(_ model: String, reason: String? = nil) {
        guard pending == nil else { return }
        let cause = reason ?? "止まった原因は確認できていません"
        pending = "モデル(\(model))が一度止まったので、起動し直して続けます(\(cause))。"
    }

    func take() -> String? {
        defer { pending = nil }
        return pending
    }
}
