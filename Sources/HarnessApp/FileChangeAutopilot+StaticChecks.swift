import Foundation
import HarnessCore

/// What a passing build and passing tests cannot show, found by reading the code.
extension FileChangeAutopilot {
    /// All that is there now.
    func staticFindings(root: URL, savedFiles: [String]) -> [BuildFailureDiagnostic] {
        let before = { [rootPath, textsBefore] in textsBefore[$0] ?? UnfinishedCodeCheck.committed($0, root: rootPath) }
        return MissingResourceCheck.diagnostics(rootURL: root) + BackgroundCallbackCheck.diagnostics(rootURL: root)
            + UnshownToolbarCheck.diagnostics(rootURL: root) + LostConfirmationCheck.diagnostics(rootURL: root)
            + DuplicateLiteralKeyCheck.diagnostics(rootURL: root) + BundledPromptCheck.diagnostics(rootURL: root)
            + UnshownButtonShapeCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
            + UnfinishedCodeCheck.diagnostics(rootURL: root, savedFiles: savedFiles, before: before)
    }

    /// The file to repair next, without what was already repaired this run: the same diagnostic again means the check or the
    /// repair is wrong, and repairing again only damages working code (2026-12-12: BackburnerServer.swift, three rounds).
    /// One file at a time, and only that one counts as repaired: the others come in the next rounds.
    func nextStaticRepair(root: URL, savedFiles: [String]) -> BuildRepairTarget? {
        let open = staticFindings(root: root, savedFiles: savedFiles).filter { !repairedStaticChecks.contains(Self.key($0)) }
        guard let path = open.first?.relativePath else { return nil }
        return BuildRepairTarget(relativePath: path, diagnostics: open.filter { $0.relativePath == path })
    }

    static func key(_ found: BuildFailureDiagnostic) -> String { found.relativePath + "|" + found.message }
}

extension BuildFailureDiagnostic {
    /// For the end of a run: the file and the first sentence of what is wrong there.
    var asRemaining: String {
        (relativePath as NSString).lastPathComponent + "（" + (message.components(separatedBy: "。").first ?? message) + "）"
    }
}
