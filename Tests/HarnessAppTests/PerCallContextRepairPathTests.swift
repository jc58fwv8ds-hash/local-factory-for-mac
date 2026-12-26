import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-26 (監督判断): PerCallContextDeleteCheck and PerCallContextMutateCheck exist as detectors, but a
/// detector that nothing ever calls through `nextStaticRepair` is a finding nobody acts on. Proves the wiring is
/// real (a finding really becomes a `BuildRepairTarget`, in order, once per file), and separately proves the
/// `makesSmallRewrites` path — where `nextStaticRepair` returns `nil` outright — still discloses the same finding
/// as 「直りきらなかった所」 rather than completing silently, the same way `SmallRewriteRunTests.whatTheCodeShowsIsOnlyTold`
/// already proves for `DuplicateLiteralKeyCheck`.
@Suite struct PerCallContextRepairPathTests {
    private static let waterMethod = """

    final class Store {
        func water(plant: Plant) {
            let context = ModelContext(container)
            plant.lastWatered = Date()
            context.insert(plant)
            try? context.save()
        }
    }
    """

    private func project(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("per-call-context-repair-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        for (path, text) in files.merging(["App.xcodeproj/project.pbxproj": "IPHONEOS_DEPLOYMENT_TARGET = 18.0;"], uniquingKeysWith: { $1 }) {
            try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        return root
    }

    /// `nextStaticRepair` really returns a `BuildRepairTarget` naming the file with the `PerCallContextMutateCheck`
    /// finding, and once it is marked repaired, asking again does not name it a second time.
    @Test @MainActor func aMutateCheckFindingBecomesARealRepairTarget() throws {
        let root = try project(["Plant.swift": "struct Plant {}" + Self.waterMethod])
        defer { try? FileManager.default.removeItem(at: root) }
        let autopilot = FileChangeAutopilot()
        autopilot.rootPath = root.path
        let first = try #require(autopilot.nextStaticRepair(root: root, savedFiles: []))
        #expect(first.relativePath == "Plant.swift")
        #expect(first.diagnostics.contains { $0.message.contains("実際には保存されません") })
        // Marking it repaired stops `nextStaticRepair` from naming it again (the loop that would otherwise ask
        // the model to fix the same file forever); it does not change the file on disk, so `verdict` — which
        // reads the code directly, not the repair-tracking set — still names it, exactly as
        // `UnshownToolbarCheckTests.everyFileGetsItsRepairAndWhatRemainsIsNamed` already proves for a different check.
        autopilot.repairedStaticChecks.formUnion(first.diagnostics.map(FileChangeAutopilot.key))
        #expect(autopilot.nextStaticRepair(root: root, savedFiles: []) == nil)
        let report = ProjectValidationReport(startedAt: .now, finishedAt: .now, checks: [])
        #expect(autopilot.verdict(fixedLeftover: false, report: report).unusable.map { $0.prefix(10) } == ["Plant.swif"])
    }

    /// The same for `PerCallContextDeleteCheck`, and two files at once: each gets its own repair round, in order,
    /// the same shape `UnshownToolbarCheckTests.everyFileGetsItsRepairAndWhatRemainsIsNamed` already proves for
    /// a different check.
    @Test @MainActor func aDeleteCheckFindingIsRepairedOncePerFileAndWhatRemainsIsNamed() throws {
        let deleteMethod = """

        final class Store {
            func delete(plant: Plant) {
                let context = ModelContext(container)
                context.delete(plant)
                try? context.save()
            }
        }
        """
        let root = try project(["Plant.swift": "struct Plant {}" + deleteMethod, "Herb.swift": "struct Herb {}" + deleteMethod.replacingOccurrences(of: "plant", with: "herb").replacingOccurrences(of: "Plant", with: "Herb")])
        defer { try? FileManager.default.removeItem(at: root) }
        let autopilot = FileChangeAutopilot()
        autopilot.rootPath = root.path
        var repaired: [String] = []
        while let next = autopilot.nextStaticRepair(root: root, savedFiles: []), repaired.count < 5 {
            repaired.append(next.relativePath)
            autopilot.repairedStaticChecks.formUnion(next.diagnostics.map(FileChangeAutopilot.key))
        }
        #expect(repaired.sorted() == ["Herb.swift", "Plant.swift"])
        let report = ProjectValidationReport(startedAt: .now, finishedAt: .now, checks: [])
        #expect(autopilot.verdict(fixedLeftover: false, report: report).unusable.map { $0.prefix(10) }.sorted() == ["Herb.swift", "Plant.swif"])
    }

    /// `makesSmallRewrites` (a request that carries its own few lines) makes `nextStaticRepair` return `nil`
    /// outright for the whole run — confirmed directly — but the final message still names the file under
    /// 「直りきらなかった所」, the same as `SmallRewriteRunTests.whatTheCodeShowsIsOnlyTold` already proves for
    /// DuplicateLiteralKeyCheck. Not a silent, falsely-complete 「できました」: the leftover is told, not hidden.
    @Test @MainActor func aSmallRewriteRunTellsTheMutateCheckFindingInsteadOfHidingIt() async throws {
        let label = "Text(\"残り\")\n    .font(.caption)", larger = "Text(\"残り\")\n    .font(.callout)"
        let rewrite = SmallRewrite(path: "First.swift", before: label.components(separatedBy: "\n"), after: larger.components(separatedBy: "\n"),
                                   changes: ["小さい文字を大きくする"])
        let instruction = VagueRequest.instruction("いい感じに直して。",
            [rewrite, SmallRewrite(path: "Second.swift", before: ["let second = 1"], after: ["let second = 2"], changes: ["値を変える"])])
        let run = try await ScriptedRun(first: label + Self.waterMethod, written: [:], checked: [], iPhone: true, instruction: instruction)
        var asked = await run.model.questions.count + run.model.readings.count
        for name in ["First.swift", "Second.swift", "?"] { asked += await run.model.instructions(for: name).count }
        #expect(asked == 0, "the mutate-check finding must not trigger a model repair attempt in this path")
        #expect(run.text("First.swift").contains(larger))
        #expect(run.good == true, "the run still completes; the leftover is disclosed, not a failure")
        #expect(run.reports.last?.contains("直りきらなかった所") == true, "\(run.reports)")
        #expect(run.reports.last?.contains("Plant.swift") != true, "the finding is in First.swift here, not a separate Plant.swift")
    }
}
