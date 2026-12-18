import Foundation
@testable import HarnessExecution
import Testing

struct PracticalLoopSupportTests {
    // MARK: State summary

    @Test func summaryRendersFixedFieldsAndConfirmedPaths() {
        var summary = PracticalRunStateSummary()
        summary.recordGeneratedFile(
            path: "App/Models.swift",
            declarations: ["struct Product: Identifiable {", "var name: String"])
        summary.passingAcceptanceTests = ["fefo"]
        summary.knownDiagnostics = ["error: cannot find 'Foo' in scope"]
        summary.recordRejection("find が 0 回現れる")
        summary.recordRejection("find が 0 回現れる")
        summary.remainingTasks = ["画面のビルドを通す"]
        let rendered = summary.rendered()
        #expect(summary.confirmedPaths == ["App/Models.swift"])
        #expect(rendered.contains("App/Models.swift"))
        #expect(rendered.contains("struct Product"))
        #expect(rendered.contains("fefo"))
        #expect(rendered.contains("画面のビルドを通す"))
        #expect(summary.rejectedReasons.count == 1)
        // Codable round trip: the file is the handoff between runs.
        let data = try! JSONEncoder().encode(summary)
        let decoded = try! JSONDecoder().decode(
            PracticalRunStateSummary.self, from: data)
        #expect(decoded == summary)
    }

    @Test func declarationIndexExtractsSurfaceOnly() {
        let source = """
        import Foundation
        struct Store {
            var items: [Int] = []
            func add(_ value: Int) { items.append(value) }
            private func helper() {}
        }
        """
        let declarations = PracticalDeclarationIndex.declarations(in: source)
        #expect(declarations.contains { $0.hasPrefix("struct Store") })
        #expect(declarations.contains { $0.contains("func add") })
        #expect(PracticalDeclarationIndex.declaredTypeNames(in: source) == ["Store"])
    }

    // MARK: Regression gate parsing

    @Test func parsesXCTestSwiftTestingAndScriptLines() {
        let output = """
        Test Case '-[Suite testAlpha]' passed (0.001 seconds).
        Test Case 'Suite.testBeta' failed (0.002 seconds).
        ✔ Test gamma() passed after 0.001 seconds.
        ✘ Test delta() recorded an issue at File.swift:10:1
        PASS fefo-order
        FAIL csv-roundtrip
        """
        let outcome = PracticalTestResults.parse(output)
        #expect(outcome.passing == ["Suite.testAlpha", "gamma", "fefo-order"])
        #expect(outcome.failing == ["Suite.testBeta", "delta", "csv-roundtrip"])
    }

    @Test func newFailuresAreOnlyBaselinePassingNowFailing() {
        var baseline = PracticalTestResults.Outcome()
        baseline.passing = ["a", "b"]
        baseline.failing = ["c"]
        var current = PracticalTestResults.Outcome()
        current.passing = ["a"]
        current.failing = ["b", "c", "d"]
        #expect(
            PracticalTestResults.newFailures(baseline: baseline, current: current)
                == ["b"])
    }

    // MARK: Settings surface guard

    private let settingsBefore = """
    enum DisplaySettings {
        static let subtitleScaleKey = "subtitleFontScale"
        static let scaleChoices: [(String, Double)] = [("小", 0.85), ("標準", 1.0)]
        static var subtitleScale: Double { value(subtitleScaleKey, 1.0) }
    }
    """

    @Test func unnamedSettingsChangeIsViolation() {
        let after = settingsBefore.replacingOccurrences(
            of: "\"subtitleFontScale\"", with: "\"subtitleScale\"")
        let violations = PracticalSettingsSurface.violations(
            before: settingsBefore, after: after,
            instruction: "字幕履歴の設定を追加して", path: "DisplaySettings.swift")
        #expect(violations.count == 1)
        #expect(violations.first?.contains("subtitleScaleKey") == true)
    }

    @Test func choicesAndDefaultChangesAreViolations() {
        let choicesChanged = settingsBefore.replacingOccurrences(
            of: "0.85", with: "0.9")
        #expect(!PracticalSettingsSurface.violations(
            before: settingsBefore, after: choicesChanged,
            instruction: "履歴を追加して", path: "DisplaySettings.swift").isEmpty)
        let defaultChanged = settingsBefore.replacingOccurrences(
            of: "value(subtitleScaleKey, 1.0)", with: "value(subtitleScaleKey, 1.2)")
        #expect(!PracticalSettingsSurface.violations(
            before: settingsBefore, after: defaultChanged,
            instruction: "履歴を追加して", path: "DisplaySettings.swift").isEmpty)
    }

    @Test func additionsAndNamedChangesAreAllowed() {
        let added = settingsBefore.replacingOccurrences(
            of: "static var subtitleScale",
            with: "static let historyLimitKey = \"subtitleHistoryLimit\"\n"
                + "    static var subtitleScale")
        #expect(PracticalSettingsSurface.violations(
            before: settingsBefore, after: added,
            instruction: "履歴を追加して", path: "DisplaySettings.swift").isEmpty)
        let renamed = settingsBefore.replacingOccurrences(
            of: "\"subtitleFontScale\"", with: "\"subtitleScaleV2\"")
        #expect(PracticalSettingsSurface.violations(
            before: settingsBefore, after: renamed,
            instruction: "subtitleScaleKey の値を変えて",
            path: "DisplaySettings.swift").isEmpty)
    }

    @Test func removalIsViolation() {
        let removed = settingsBefore.replacingOccurrences(
            of: "    static let scaleChoices: [(String, Double)] = [(\"小\", 0.85), (\"標準\", 1.0)]\n",
            with: "")
        #expect(!PracticalSettingsSurface.violations(
            before: settingsBefore, after: removed,
            instruction: "履歴を追加して", path: "DisplaySettings.swift").isEmpty)
    }

    // MARK: Type contract

    @Test func unknownTypesExcludeDeclaredDefinedAndSystem() {
        let source = """
        struct DashboardView: View {
            var store: InventoryStore
            var body: some View {
                VStack { Text(store.title); MysteryWidget() }
            }
        }
        """
        let unknown = PracticalTypeContract.unknownTypes(
            in: source, declared: ["InventoryStore"])
        #expect(unknown == ["MysteryWidget"])
    }

    @Test func hugeFilesAreNotFullyDescribed() {
        let small = "struct A { var x: Int }"
        let huge = (0..<200).map { "func f\($0)() {}" }.joined(separator: "\n")
        #expect(PracticalDeclarationIndex.fullyDescribes(source: small))
        #expect(!PracticalDeclarationIndex.fullyDescribes(source: huge))
    }

    @Test func memberAccessAndStringsAreNotTypeReferences() {
        let source = """
        let label = "MysteryWidget"
        let color = Color.red
        let value = store.ProductCount
        """
        #expect(PracticalTypeContract.unknownTypes(
            in: source, declared: []).isEmpty)
    }

    // MARK: Anchor diagnostics

    @Test func absentAnchorShowsNearestExactLine() {
        let content = "let title = \"在庫\"\nfunc saveInventory() { persist() }\nlet x = 1\n"
        let d = PracticalAnchorDiagnostics.diagnose(
            content: content, find: "func saveInventry() { persist() }")
        #expect(d.contains("L2"))
        #expect(d.contains("saveInventory"))
    }

    @Test func ambiguousAnchorListsOccurrenceLines() {
        let content = "reset()\nfoo()\nreset()\n"
        let d = PracticalAnchorDiagnostics.diagnose(content: content, find: "reset()")
        #expect(d.contains("2 回"))
        #expect(d.contains("L1") && d.contains("L3"))
    }

    @Test func fingerprintIgnoresBatchOrder() {
        let a = PracticalAnchorDiagnostics.fingerprint(edits: [
            (path: "A.swift", find: "x", replace: "y", content: nil),
            (path: "B.swift", find: "p", replace: "q", content: nil)])
        let b = PracticalAnchorDiagnostics.fingerprint(edits: [
            (path: "B.swift", find: "p", replace: "q", content: nil),
            (path: "A.swift", find: "x", replace: "y", content: nil)])
        #expect(a == b)
    }
}
