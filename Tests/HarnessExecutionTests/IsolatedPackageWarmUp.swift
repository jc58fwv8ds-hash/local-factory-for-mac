import Foundation
@testable import HarnessExecution

/// Runs one isolated operation to its end on a fresh package, before a test starts the one it stops midway.
///
/// A fresh package has an empty module cache of its own, so SwiftPM first compiles the system modules (Foundation,
/// Testing) into it. Measured on an idle Mac (2026-12-23), from the start of the host to the start of the child: `test`
/// 31.8 s cold and 2.5 s warm, `build` (manifest child) 9.3 s cold and 3.0 s warm. A window of 10-15 s for "the child
/// started" therefore measured that compile, not the child. Write the package with its child switched off, warm it up,
/// then switch the child on.
///
/// The evidence stays inside the scratch directory, so the test's own receipts hold only the operation under test.
func warmUpIsolatedPackage(candidate: URL, root: URL, operation: IsolatedPackageExecution.Operation) async throws {
    let evidence = root.appendingPathComponent(".harness-execution/warm-up")
    let result = try await IsolatedPackageExecution(candidate: candidate, root: root, taskID: "warm-up", protectedPaths: ["Package.swift"])
        .execute(operation, evidence: evidence)
    guard result.exitCode == 0 else { throw IsolatedPackageExecution.Failure.failed }
}
