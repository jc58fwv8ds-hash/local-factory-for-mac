import Foundation
import HarnessCore

extension FileChangeAutopilot {
    /// Why nothing could be verified although the code is not to blame.
    func unverifiedReason(_ assessment: ValidationFailureAssessment, _ report: ProjectValidationReport) -> String {
        guard assessment.domain == .dependency, let reason = PackageTrouble.reason(output: Self.failing(report), rootURL: URL(fileURLWithPath: rootPath))
        else { return assessment.title }
        return reason
    }

    /// A project whose packages cannot be fetched builds with no change to its code. A request is not begun on it: whatever were
    /// written could not even be compiled. Not when the request is about the packages. Ends the run and returns true then.
    func waitsForPackages(_ assessment: ValidationFailureAssessment, _ report: ProjectValidationReport) -> Bool {
        let root = URL(fileURLWithPath: rootPath)
        guard assessment.domain == .dependency, let reason = PackageTrouble.reason(output: Self.failing(report), rootURL: root),
              !PackageTrouble.isSubject(of: Self.currentRequest(root: rootPath) ?? "", rootURL: root) else { return false }
        finish(reason + (savedFiles.isEmpty ? "頼まれたことは、まだ始めていません。ファイルも変えていません。" : "ここまでに書いたファイルは保存してあります。")
            + "取ってこられるようになってから「続けて」と書けば、もう一度確かめて、頼まれたことに進みます。")
        return true
    }

    private static func failing(_ report: ProjectValidationReport) -> String {
        report.checks.filter { !$0.succeeded }.map(\.output).joined(separator: "\n")
    }
}
