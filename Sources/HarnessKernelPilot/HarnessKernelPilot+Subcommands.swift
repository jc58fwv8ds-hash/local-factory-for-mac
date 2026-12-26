import Foundation
import TaskOrchestrator
import HarnessCore
import HarnessExecution
import HarnessKernelContracts

extension HarnessKernelPilot {
    /// One of the pilot's auxiliary subcommands, each a self-contained dispatch to its own Command/Runner type: true
    /// once `arguments` named one and it ran; false means `run()` should fall through to the default built-in
    /// smoke pilot instead. Split out of `run()` as its own function since every branch here reads only
    /// `arguments` and returns immediately — none shares the mutable state (`arguments` itself gets trimmed after
    /// this, `instruction`, `attempts`, …) the default flow threads through its loop.
    static func runNamedSubcommand(_ arguments: [String]) async throws -> Bool {
        if arguments.dropFirst().first == "--local-verifier-experiment" {
            try await LocalVerifierExperiment.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--isolated-package-host", arguments.count == 7 {
            let candidate = URL(fileURLWithPath: arguments[2]).standardizedFileURL.resolvingSymlinksInPath()
            let root = URL(fileURLWithPath: arguments[3]).standardizedFileURL.resolvingSymlinksInPath()
            guard let operation = IsolatedPackageExecution.Operation(rawValue: arguments[5]) else { throw IsolatedPackageExecution.Failure.invalidScope }
            let adapter = IsolatedPackageExecution(candidate: candidate, root: root, taskID: root.lastPathComponent,
                protectedPaths: ["Package.swift"], stable: URL(fileURLWithPath: arguments[6]))
            _ = try await GeneratedCodeExecutionGate.executePackage(adapter, operation: operation, evidence: URL(fileURLWithPath: arguments[4]))
            return true
        }
        if arguments.dropFirst().first == "--execution-supervisor", arguments.count == 3 {
            try await ExecutionSupervisor.serve(directory: URL(fileURLWithPath: arguments[2]))
            return true
        }
        if arguments.dropFirst().first == "--isolated-validate-resume" {
            try await IsolatedValidationResume.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--batch-recover" {
            try await BatchRecoveryCommand.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-phase6-case" {
            try await VerifierPhase6Command.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-phase5-case" {
            try await VerifierPhase5Command.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-phase4-case" {
            try await VerifierPhase4Command.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-phase3-case" {
            try await VerifierPhase3Command.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-arms" {
            try VerifierArmsCommand.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--verifier-admit" {
            try VerifierAdmissionCommand.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--requirement-verify" {
            try await BatchRequirementFinalizeCommand.finalize(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--inference-health-baseline" {
            try await InferenceHealthGate.establishBaseline(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--analysis-task" {
            try await AnalysisTaskRunner.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--repair-task" {
            try await RepairTaskRunner.run(arguments)
            return true
        }
        if arguments.dropFirst().first?.hasPrefix("--suite-") == true
            || arguments.dropFirst().first == "--partial-repair-livefire"
            || arguments.dropFirst().first == "--partial-repair-normalpath"
            || arguments.dropFirst().first == "--reverification-value-livefire" {
            try await SuiteCommand.run(arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-batch-resume" {
            try await BatchCanaryRunner.resume(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-batch" {
            try await BatchCanaryRunner.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-bootstrap" {
            try await CanaryBootstrapExporter.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-small-package" {
            try await SmallCanaryRunner.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-local-status" {
            try await DogfoodLocalStatusCommand.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--shadow-task" {
            try DogfoodShadowProbe.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-personal-memory-deterministic" {
            try await DogfoodCanaryRunner.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--canary-watch-status" {
            try await DogfoodCanaryWatchRunner.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--check-package" {
            try await ProjectTaskVerification.check(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--inspect-device" {
            try await DevicePreparationProbe.run(arguments: arguments)
            return true
        }
        if ["--edit-project", "--edit-checked-package"].contains(arguments.dropFirst().first ?? "") {
            try await ProjectTaskRunner.run(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--practical-new-app" {
            try await PracticalTaskRunner.runNewApp(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--practical-repo-task" {
            try await PracticalTaskRunner.runRepoTask(arguments: arguments)
            return true
        }
        if arguments.dropFirst().first == "--practical-install" {
            try await PracticalTaskRunner.runInstall(arguments: arguments)
            return true
        }
        return false
    }
}
