import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26 (監督 instruction): confirms the exact text this synthesizer produces for the real `Plant`/`Store`
/// evidence — this precise source, dropped into a scratch copy of
/// `~/local-factory-evidence-20261224/accept/after-redo-1a` and built/run on a dedicated, since-deleted Simulator,
/// failed on the real unrepaired code (`store.plants.count == 2` and both `note` checks) the same way
/// `candidate2-demo-20261226`'s hand-written `TwoRecordIdentityDemoTests.swift` did, then passed after the same
/// known fix (`plant-fix.diff`) was applied and the app was cleanly reinstalled. This test pins the generator's
/// output so that red/green result stays reproducible without repeating the Simulator run every time.
struct SwiftDataRoundTripTestSynthesizerTests {
    @Test func theRealPlantStorePlanProducesTheExpectedSource() {
        let plan = SwiftDataRoundTripTestSynthesizer.Plan(
            testModule: "ShokubutsuMizuyariKanriSuru4", modelType: "Plant", storeType: "Store", creationMethod: "add",
            firstRecordArguments: [("name", "\"バジル\""), ("interval", "3")],
            secondRecordArguments: [("name", "\"モンステラ\""), ("interval", "7")],
            identifyingProperty: "name", firstRecordIdentity: "\"バジル\"", secondRecordIdentity: "\"モンステラ\"",
            readProperty: "plants",
            mutations: [.init(method: "updateNote", recordLabel: "plant", property: "note", firstValue: "\"バジルのメモ\"", secondValue: "\"モンステラのメモ\"")]
        )
        let text = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(text.contains("@testable import ShokubutsuMizuyariKanriSuru4"))
        #expect(text.contains("let store = Store()"))
        #expect(text.contains("store.add(name: \"バジル\", interval: 3)"))
        #expect(text.contains("let first = store.plants.first { $0.name == \"バジル\" }!"))
        #expect(text.contains("store.updateNote(plant: first, note: \"バジルのメモ\")"))
        #expect(text.contains("store.updateNote(plant: second, note: \"モンステラのメモ\")"))
        #expect(text.contains("#expect(store.plants.count == 2, \"both records are still there, not merged into one\")"))
        #expect(text.contains("#expect(read1?.note == \"バジルのメモ\""))
        #expect(text.contains("#expect(read2?.note == \"モンステラのメモ\""))
    }

    /// Two mutation methods, not one, each applied to both records in turn — the generator does not assume there
    /// is exactly one mutation method, the real `Plant`/`Store` evidence's own shape with `water` and `updateNote`.
    @Test func multipleMutationsAreEachAppliedToBothRecords() {
        let plan = SwiftDataRoundTripTestSynthesizer.Plan(
            testModule: "App", modelType: "Item", storeType: "Store", creationMethod: "add",
            firstRecordArguments: [("name", "\"A\"")], secondRecordArguments: [("name", "\"B\"")],
            identifyingProperty: "name", firstRecordIdentity: "\"A\"", secondRecordIdentity: "\"B\"",
            readProperty: "items",
            mutations: [.init(method: "rename", recordLabel: "item", property: "name", firstValue: "\"A2\"", secondValue: "\"B2\""),
                        .init(method: "tag", recordLabel: "item", property: "tag", firstValue: "\"x\"", secondValue: "\"y\"")]
        )
        let text = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(text.contains("store.rename(item: first, name: \"A2\")"))
        #expect(text.contains("store.rename(item: second, name: \"B2\")"))
        #expect(text.contains("store.tag(item: first, tag: \"x\")"))
        #expect(text.contains("store.tag(item: second, tag: \"y\")"))
        #expect(text.contains("#expect(read1?.name == \"A2\""))
        #expect(text.contains("#expect(read2?.tag == \"y\""))
    }

    /// 2026-12-26: `plan(testModule:modelSource:)` reads `Plan`'s fields mechanically off `Plant.swift`'s own real
    /// source (the after-redo-1a incident, verbatim) — `add` as the creation method (not `water`/`updateNote`,
    /// whose parameter lists name `Plant` itself), `updateNote` as the one mutation method found (`water` changes
    /// `lastWatered`, a `Date`, not one of the model's `String` properties this prototype looks for), `name` as
    /// the identifying property, `plants` as the read property. An earlier version of this extraction had a real
    /// bug here — the condition meant to exclude a func whose own parameter is the model type instead matched by
    /// coincidence on `add`'s `name:` parameter label, so `add` itself was never recognized as a creation method
    /// at all; this test both documents the correct, fixed behavior and would have caught that regression.
    @Test func theRealEvidenceExtractsTheSameFactsAsTheHandBuiltPlan() throws {
        let text = """
        import Foundation
        import SwiftData

        @Model
        final class Plant {
            var id: UUID
            var name: String
            var interval: Int
            var lastWatered: Date
            @Attribute(.unique) var note: String = ""

            init(id: UUID = UUID(), name: String, interval: Int, lastWatered: Date = Date()) {
                self.id = id; self.name = name; self.interval = interval; self.lastWatered = lastWatered
            }
        }

        @Observable
        final class Store {
            let container: ModelContainer
            init() { container = try! ModelContainer(for: Plant.self) }

            var plants: [Plant] {
                let context = ModelContext(container)
                return (try? context.fetch(FetchDescriptor<Plant>())) ?? []
            }

            func add(name: String, interval: Int) {
                let context = ModelContext(container)
                let plant = Plant(name: name, interval: interval, lastWatered: Date())
                context.insert(plant)
                try? context.save()
            }

            func water(plant: Plant) {
                let context = ModelContext(container)
                plant.lastWatered = Date()
                context.insert(plant)
                try? context.save()
            }

            func updateNote(plant: Plant, note: String) {
                let context = ModelContext(container)
                context.insert(plant)
                plant.note = note
                try? context.save()
            }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.storeType == "Store" && plan.creationMethod == "add" && plan.readProperty == "plants" && plan.identifyingProperty == "name")
        #expect(plan.mutations.map(\.method) == ["updateNote"])
        #expect(plan.mutations.first?.recordLabel == "plant" && plan.mutations.first?.property == "note")
    }

    /// The missing wiring itself (2026-12-26, 監督 instruction "配線本体へ進めて"): `install` writes the generated
    /// test into a real folder on disk — the one step that lets a project's own existing build+test execution path
    /// (`XcodeProjectValidationService`, already wired into `FileChangeAutopilot`) pick it up with no further code.
    @Test func installWritesTheSynthesizedTestIntoTheTestsFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataRoundTripInstallTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let modelSource = """
        @Model
        final class Plant {
            var name: String
            var note: String = ""
        }
        final class Store {
            var plants: [Plant] { [] }
            func add(name: String) { let plant = Plant(); _ = plant }
            func updateNote(plant: Plant, note: String) { plant.note = note }
        }
        """
        let installed = try SwiftDataRoundTripTestSynthesizer.install(modelSource: modelSource, testModule: "App", testsFolder: folder)
        #expect(installed)
        let written = try String(contentsOf: folder.appendingPathComponent("GeneratedRoundTripTests.swift"), encoding: .utf8)
        #expect(written.contains("@testable import App"))
        #expect(written.contains("store.updateNote(plant: first, note:"))
    }

    /// When `plan(...)` itself can't extract the facts it needs, `install` writes nothing rather than guess.
    @Test func installWritesNothingWhenThePlanCannotBeExtracted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataRoundTripInstallTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let installed = try SwiftDataRoundTripTestSynthesizer.install(modelSource: "struct NotAModel {}", testModule: "App", testsFolder: folder)
        #expect(!installed)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    private static let modelSource = """
    @Model
    final class Plant {
        var name: String
        var note: String = ""
    }
    final class Store {
        var plants: [Plant] { [] }
        func add(name: String) { let plant = Plant(); _ = plant }
        func updateNote(plant: Plant, note: String) { plant.note = note }
    }
    """

    /// The pipeline-safe entry point (2026-12-26, 監督 instruction "起点配線"): the ordinary case, a fresh folder
    /// with only the user's own, unrelated test, still gets the generated test installed.
    @Test func installIfSafeWritesIntoAFolderWithAnUnrelatedExistingTest() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallIfSafeTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "@Test func somethingElseEntirely() {}\n".write(
            to: folder.appendingPathComponent("UnrelatedTests.swift"), atomically: true, encoding: .utf8
        )
        let installed = try SwiftDataRoundTripTestSynthesizer.installIfSafe(modelSource: Self.modelSource, testModule: "App", testsFolder: folder)
        #expect(installed)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("GeneratedRoundTripTests.swift").path))
    }

    /// Re-running over the generator's own earlier output (same marker comment) is a safe refresh, not a clobber.
    @Test func installIfSafeRefreshesItsOwnEarlierOutput() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallIfSafeTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try SwiftDataRoundTripTestSynthesizer.install(modelSource: Self.modelSource, testModule: "App", testsFolder: folder))
        #expect(try SwiftDataRoundTripTestSynthesizer.installIfSafe(modelSource: Self.modelSource, testModule: "App", testsFolder: folder))
    }

    /// A real, user-authored file that happens to have the exact same name is never overwritten.
    @Test func installIfSafeNeverOverwritesAUserFileWithTheSameName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallIfSafeTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let userOwn = "// hand-written, nothing to do with the generator\n@Test func myOwnTest() {}\n"
        try userOwn.write(to: folder.appendingPathComponent("GeneratedRoundTripTests.swift"), atomically: true, encoding: .utf8)
        let installed = try SwiftDataRoundTripTestSynthesizer.installIfSafe(modelSource: Self.modelSource, testModule: "App", testsFolder: folder)
        #expect(!installed)
        let unchanged = try String(contentsOf: folder.appendingPathComponent("GeneratedRoundTripTests.swift"), encoding: .utf8)
        #expect(unchanged == userOwn)
    }

    /// A different existing test file that already defines a function with the exact same name the generator would
    /// use is left alone too — writing the generated test would be a duplicate-symbol build break, not a feature.
    @Test func installIfSafeSkipsWhenTheFunctionNameAlreadyExistsElsewhere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallIfSafeTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "@Test func twoRecordsEachKeepTheirOwnIdentityAndMutationsForPlant() {}\n".write(
            to: folder.appendingPathComponent("HandWrittenTests.swift"), atomically: true, encoding: .utf8
        )
        let installed = try SwiftDataRoundTripTestSynthesizer.installIfSafe(modelSource: Self.modelSource, testModule: "App", testsFolder: folder)
        #expect(!installed)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("GeneratedRoundTripTests.swift").path))
    }

    // MARK: - Multiple @Model types (2026-12-26, 監督 instruction「複数@Model型がある場合の扱い」)
    //
    // No real project in the 68-project evidence corpus has more than one genuinely distinct `@Model` type — every
    // "multiple @Model" hit there is the same, single known artifact (a duplicate project folder, misspelled
    // "ShokubutsuMizuyariKanriSuri4" next to the real "...Suru4", byte-identical `diff`, confirmed directly) rather
    // than a second real model. These tests therefore validate the generalization against hand-built fixtures, not
    // real evidence; `RESULTS.md` section 18 records this explicitly.

    private static let twoModelsSharedStore = """
    @Model
    final class Plant {
        var name: String
        var note: String = ""
    }
    @Model
    final class Task {
        var title: String
        var detail: String = ""
    }
    final class Store {
        var plants: [Plant] { [] }
        var tasks: [Task] { [] }
        func addPlant(name: String) { let plant = Plant(); _ = plant }
        func updateNote(plant: Plant, note: String) { plant.note = note }
        func addTask(title: String) { let task = Task(); _ = task }
        func updateDetail(task: Task, detail: String) { task.detail = detail }
    }
    """

    private static let twoModelsSeparateStores = """
    @Model
    final class Plant {
        var name: String
        var note: String = ""
    }
    @Model
    final class Task {
        var title: String
        var detail: String = ""
    }
    final class PlantStore {
        var plants: [Plant] { [] }
        func add(name: String) { let plant = Plant(); _ = plant }
        func updateNote(plant: Plant, note: String) { plant.note = note }
    }
    final class TaskStore {
        var tasks: [Task] { [] }
        func add(title: String) { let task = Task(); _ = task }
        func updateDetail(task: Task, detail: String) { task.detail = detail }
    }
    """

    /// `plan(...)` (the single-model, pre-existing entry point) is unchanged: still exactly the first model found,
    /// whether or not the source happens to declare more than one — the single-type path is not broken.
    @Test func planStillReturnsOnlyTheFirstModelUnchanged() throws {
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: Self.twoModelsSharedStore))
        #expect(plan.modelType == "Plant")
    }

    /// Two models sharing one store both resolve, each to its own plan and its own generated function name.
    @Test func plansCoverBothModelsWhenTheyShareOneStore() {
        let plans = SwiftDataRoundTripTestSynthesizer.plans(testModule: "App", modelSource: Self.twoModelsSharedStore)
        #expect(Set(plans.map(\.modelType)) == ["Plant", "Task"])
        for plan in plans {
            let text = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
            #expect(text.contains("@Test func twoRecordsEachKeepTheirOwnIdentityAndMutationsFor\(plan.modelType)()"))
        }
    }

    /// Two models with two separate, dedicated stores also both resolve — the store search is not "the first
    /// non-model class found", it is "the first one that actually has this model's own read property".
    @Test func plansCoverBothModelsWithTheirOwnSeparateStores() {
        let plans = SwiftDataRoundTripTestSynthesizer.plans(testModule: "App", modelSource: Self.twoModelsSeparateStores)
        #expect(Set(plans.map(\.modelType)) == ["Plant", "Task"])
        #expect(plans.first(where: { $0.modelType == "Plant" })?.storeType == "PlantStore")
        #expect(plans.first(where: { $0.modelType == "Task" })?.storeType == "TaskStore")
    }

    /// `installAllIfSafe` writes one distinct, non-colliding file per model, each with the matching generated
    /// function name — proof the file/function naming actually avoids the collision multiple models could cause.
    @Test func installAllIfSafeWritesOneFilePerModelWithNoCollision() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallAllTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let installed = try SwiftDataRoundTripTestSynthesizer.installAllIfSafe(modelSource: Self.twoModelsSharedStore, testModule: "App", testsFolder: folder)
        #expect(Set(installed) == ["Plant", "Task"])
        let plantText = try String(contentsOf: folder.appendingPathComponent("GeneratedPlantRoundTripTests.swift"), encoding: .utf8)
        let taskText = try String(contentsOf: folder.appendingPathComponent("GeneratedTaskRoundTripTests.swift"), encoding: .utf8)
        #expect(plantText.contains("twoRecordsEachKeepTheirOwnIdentityAndMutationsForPlant"))
        #expect(taskText.contains("twoRecordsEachKeepTheirOwnIdentityAndMutationsForTask"))
    }

    /// A model whose shape can't be resolved is left out without blocking the model that can be (fail-closed per
    /// model, not all-or-nothing) — `Broken` has no creation method building it locally, so it is skipped.
    @Test func installAllIfSafeSkipsOnlyTheModelItCannotResolve() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftDataInstallAllTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let text = """
        @Model
        final class Plant {
            var name: String
            var note: String = ""
        }
        @Model
        final class Broken {
            var name: String
        }
        final class Store {
            var plants: [Plant] { [] }
            var brokens: [Broken] { [] }
            func addPlant(name: String) { let plant = Plant(); _ = plant }
            func updateNote(plant: Plant, note: String) { plant.note = note }
        }
        """
        let installed = try SwiftDataRoundTripTestSynthesizer.installAllIfSafe(modelSource: text, testModule: "App", testsFolder: folder)
        #expect(installed == ["Plant"])
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("GeneratedPlantRoundTripTests.swift").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("GeneratedBrokenRoundTripTests.swift").path))
    }
}
