import Foundation
import HarnessCore

/// What a passing build and passing tests cannot show, found by reading the code.
extension FileChangeAutopilot {
    /// All that is there now.
    func staticFindings(root: URL, savedFiles: [String]) -> [BuildFailureDiagnostic] {
        let before = { [rootPath, textsBefore] in textsBefore[$0] ?? UnfinishedCodeCheck.committed($0, root: rootPath) }
        return MissingResourceCheck.diagnostics(rootURL: root) + BackgroundCallbackCheck.diagnostics(rootURL: root)
            + SharedIdentityCheck.diagnostics(rootURL: root) + DirectStoreAccessCheck.diagnostics(rootURL: root)
            + DeadLongPressGestureCheck.diagnostics(rootURL: root) + EditOnlyDeleteSwipeCheck.diagnostics(rootURL: root)
            + NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + UnshownToolbarCheck.diagnostics(rootURL: root) + LostConfirmationCheck.diagnostics(rootURL: root)
            + DuplicateSwipeActionCheck.diagnostics(rootURL: root) + PerCallContextDeleteCheck.diagnostics(rootURL: root)
            + PerCallContextMutateCheck.diagnostics(rootURL: root)
            + DuplicateLiteralKeyCheck.diagnostics(rootURL: root) + BundledPromptCheck.diagnostics(rootURL: root)
            + UnshownButtonShapeCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + UnfinishedCodeCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + UnopenedScreenCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + LostObjectChangeCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + UnreadInputCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + StoredDataCheck.diagnostics(request: Self.currentRequest(root: rootPath), rootURL: root, savedFiles: savedFiles, before: before)
            + LostFunctionCheck.diagnostics(request: Self.currentRequest(root: rootPath), rootURL: root, savedFiles: savedFiles, before: before)
            + LookOnlyCheck.diagnostics(request: Self.currentRequest(root: rootPath), rootURL: root, savedFiles: savedFiles, before: before)
            + MeasuredLookCheck.diagnostics(request: Self.currentRequest(root: rootPath), rootURL: root, savedFiles: savedFiles)
    }

    /// What a file's change takes away although only another look was asked for; found without asking a model.
    func lostForLook(_ session: FileChangeSession, _ proposal: FileChangeProposal) -> String? {
        guard LookOnlyCheck.isAsked(session.artifactPlan?.instruction ?? ""), proposal.relativePath.hasSuffix(".swift") else { return nil }
        let others = Set(savedFiles).subtracting([proposal.relativePath]).map { path in
            (before: textsBefore[path] ?? "", after: (try? String(contentsOfFile: rootPath + "/" + path, encoding: .utf8)) ?? "")
        }
        let lost = LookOnlyCheck.lost(before: proposal.originalContent, after: proposal.proposedContent, elsewhere: others)
        return lost.isEmpty ? nil : LookOnlyCheck.message(lost)
    }

    /// What a file's change leaves of the old look although a picture's measured rules came with the request.
    func leftOfOldLook(_ session: FileChangeSession, _ proposal: FileChangeProposal) -> String? {
        MeasuredLookCheck.left(request: session.artifactPlan?.instruction ?? "", path: proposal.relativePath, text: proposal.proposedContent)
    }

    /// The file to repair next, without what was already repaired this run: the same diagnostic again means the check or the
    /// repair is wrong, and repairing again only damages working code (2026-12-12: BackburnerServer.swift, three rounds).
    /// One file at a time, and only that one counts as repaired: the others come in the next rounds.
    func nextStaticRepair(root: URL, savedFiles: [String]) -> BuildRepairTarget? {
        if makesSmallRewrites { return nil }
        let open = staticFindings(root: root, savedFiles: savedFiles).filter { !repairedStaticChecks.contains(Self.key($0)) }
        guard let path = open.first?.relativePath else { return nil }
        return BuildRepairTarget(relativePath: path, diagnostics: open.filter { $0.relativePath == path })
    }

    /// A rest of the old look counts once per file: its message quotes the code, which each repair changes.
    static func key(_ found: BuildFailureDiagnostic) -> String {
        found.relativePath + "|" + (found.message.hasPrefix(MeasuredLookCheck.opening) ? MeasuredLookCheck.opening : found.message)
    }
}

extension BuildFailureDiagnostic {
    /// For the end of a run: the file and the first sentence of what is wrong there.
    var asRemaining: String {
        (relativePath as NSString).lastPathComponent + "（" + (message.components(separatedBy: "。").first ?? message) + "）"
    }
}
