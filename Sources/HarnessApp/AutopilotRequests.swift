import Foundation
import HarnessCore
import Observation

/// A request typed in the code chat to be built 「おまかせ」 (2026-11-10, the user: 「開発経験がないユーザーも君とのここでの
/// やり取りみたいにパイプコーディングできる様に」): the inspector opens the file sheet, plans the files and runs them.
@MainActor
@Observable
final class AutopilotRequests {
    static let shared = AutopilotRequests()

    struct Request: Equatable, Identifiable {
        let id = UUID()
        let projectID: UUID
        let text: String
    }

    var pending: Request?

    /// How a store answered a pending request: started it, owns it but is busy (it stays pending), or it is
    /// not that store's project.
    enum Consumption { case consumed, busy, notOwned }

    /// Stores that consume pending requests without any view being mounted (2026-12-16: consumption lived only
    /// in ActivityInspectorView's onChange, and with the inspector hidden the request sat pending forever after
    /// 「おまかせで進めます」). Weak, so a closed store stops being asked.
    @ObservationIgnored private var consumers: [WeakConsumer] = []
    private struct WeakConsumer { weak var store: WorkspaceStore? }

    func registerConsumer(_ store: WorkspaceStore) {
        consumers.removeAll { $0.store == nil || $0.store === store }
        consumers.append(WeakConsumer(store: store))
    }

    /// Takes the pending request, clearing it first so it can never be started twice.
    func takePending() -> Request? {
        defer { pending = nil }
        return pending
    }
    /// The last request per project, for 「続けて」 (2026-11-10).
    private(set) var lastText: [UUID: String] = [:]
    /// Asked, but answered with a question instead of a run: what 「続けて」 takes up.
    func remembers(_ text: String, projectID: UUID) { lastText[projectID] = text }

    /// Requests waiting their turn, per project: a message with several things to fix becomes several runs, one after
    /// another (2026-11-12, the user: the chat and its pictures sent as they are, and the Factory does the rest, for any app).
    private(set) var queued: [UUID: [String]] = [:]
    /// How many requests the current batch of a project had, and how many ended well, for the report at the end.
    private(set) var batch: [UUID: (total: Int, done: Int, good: Int)] = [:]

    func request(_ text: String, projectID: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lastText[projectID] = trimmed
        let request = Request(projectID: projectID, text: trimmed)
        pending = request
        consumers.removeAll { $0.store == nil }
        for consumer in consumers {
            guard let store = consumer.store else { continue }
            if store.autopilotConsumption(requests: self) != .notOwned { break }
        }
    }

    /// The requests of a split message not yet done well, kept across restarts, for 「続けて」 (2026-11-12: a new version
    /// of the Factory was installed mid-batch and the rest of the list was gone).
    @ObservationIgnored var store: UserDefaults = .standard
    private func unfinishedKey(_ projectID: UUID) -> String { "harness.autopilot.unfinished.\(projectID.uuidString)" }
    func unfinished(projectID: UUID) -> [String] { store.stringArray(forKey: unfinishedKey(projectID)) ?? [] }
    private func setUnfinished(_ items: [String], projectID: UUID) {
        if items.isEmpty { store.removeObject(forKey: unfinishedKey(projectID)) } else { store.set(items, forKey: unfinishedKey(projectID)) }
    }
    /// What the person asked for, in their own words, kept across restarts and through every 「続けて」: the automatic installs
    /// after a run are counted by it (2026-12-23). What is planned from holds pictures and findings that differ each time.
    static func askedKey(_ projectID: UUID) -> String { "harness.autopilot.asked.\(projectID.uuidString)" }
    func asked(projectID: UUID) -> String { store.string(forKey: Self.askedKey(projectID)) ?? lastText[projectID] ?? "" }
    func asks(_ words: String, projectID: UUID) {
        guard !CodeChatIntent.isContinue(words) else { return }
        store.set(words.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.askedKey(projectID))
    }

    /// A new request replaces what was left of an earlier one (2026-11-17: 「続けて」 after a new request ran the old split
    /// requests' leftovers, written for the recognizer the new request had just replaced).
    func forgetUnfinished(projectID: UUID) {
        forgetRun(projectID: projectID)
        setUnfinished([], projectID: projectID)
        queued[projectID] = nil
        batch[projectID] = nil
    }

    /// The request now running, removed from the unfinished list when it ends well.
    private var running: [UUID: String] = [:]

    /// Several requests: the first runs now, the rest wait for `ended`.
    func request(all texts: [String], projectID: UUID) {
        let items = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let first = items.first else { return }
        if items.count > 1 { setUnfinished(items, projectID: projectID) }
        // The last one left of a split message is on the list too (2026-12-24: it stayed there after it was done).
        running[projectID] = unfinished(projectID: projectID).contains(first) ? first : nil
        queued[projectID] = Array(items.dropFirst())
        batch[projectID] = items.count > 1 ? (items.count, 0, 0) : nil
        request(first, projectID: projectID)
    }

    var hasWaiting: (UUID) -> Bool { { [queued] in !(queued[$0] ?? []).isEmpty } }

    /// A run of the project ended (`good` when it finished well): the next waiting request starts. Returns the batch's
    /// tally when its last request has ended.
    @discardableResult
    func ended(projectID: UUID, good: Bool) -> (total: Int, good: Int)? {
        if good, let done = running[projectID] {
            var left = unfinished(projectID: projectID)
            if let index = left.firstIndex(of: done) { left.remove(at: index) }
            setUnfinished(left, projectID: projectID)
        }
        running[projectID] = nil
        if var tally = batch[projectID] {
            tally.done += 1; tally.good += good ? 1 : 0
            batch[projectID] = tally
        }
        if var waiting = queued[projectID], !waiting.isEmpty {
            let next = waiting.removeFirst()
            queued[projectID] = waiting
            running[projectID] = next
            request(next, projectID: projectID)
            return nil
        }
        defer { batch[projectID] = nil }
        return batch[projectID].map { ($0.total, $0.good) }
    }

    func cancelWaiting(projectID: UUID) {
        queued[projectID] = nil
        batch[projectID] = nil
    }
}

/// What the app is for, given with every request from the chat (2026-11-12, the user: 「リアルタイム翻訳ということを忘れないで」).
/// The fixes made 14Translate wait for silence before translating, though its description says it translates in real time.
enum AutopilotPurpose {
    static func instruction(_ request: String, summary: String, root: String? = nil) -> String {
        let purpose = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        // How the bundled model wants its prompts written, when the code writes them by hand (2026-11-16).
        let notes = (root.flatMap { BundledModelNotes.notes(rootURL: URL(fileURLWithPath: $0)) }.map { "\n\n" + $0 } ?? "")
            + (root.flatMap { DevicePlatformNotes.notes(root: $0) }.map { "\n\n" + $0 } ?? "")
            + (root.flatMap { freshFindings(request, root: $0) }.map { "\n\n" + $0 } ?? "")
        guard !purpose.isEmpty else { return request + notes }
        return request + "\n\nこのアプリの目的(直すときもこれを外さないこと。速さ・使い方・前提を含む): " + String(purpose.prefix(600)) + notes
    }

    /// A request kept with what was found when it was sent, run later by 「続けて」: what the code shows now goes with it
    /// too (2026-11-19: the Factory learned to say 「その行を消すだけでよい」, but the kept requests carried the older words,
    /// and the same step was rejected three more times).
    static func freshFindings(_ request: String, root: String) -> String? {
        guard request.contains("調べてわかったこと") else { return nil }
        let fresh = NotWorkingHints.hints(rootURL: URL(fileURLWithPath: root), request: request).filter { !request.contains($0) }
        return fresh.isEmpty ? nil : "いまのコードを調べ直してわかったこと(上の「調べてわかったこと」と食い違うときは、こちらを使うこと):\n" + fresh.joined(separator: "\n")
    }
}

