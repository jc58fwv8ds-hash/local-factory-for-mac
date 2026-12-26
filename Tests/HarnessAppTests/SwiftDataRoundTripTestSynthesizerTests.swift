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
            mutations: [.init(method: "updateNote", recordLabel: "plant", property: "note", newValue: "\"更新済み\"")]
        )
        let text = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(text.contains("@testable import ShokubutsuMizuyariKanriSuru4"))
        #expect(text.contains("let store = Store()"))
        #expect(text.contains("store.add(name: \"バジル\", interval: 3)"))
        #expect(text.contains("let first = store.plants.first { $0.name == \"バジル\" }!"))
        #expect(text.contains("let originalFirstNote = first.note"))
        #expect(text.contains("let originalSecondNote = second.note"))
        // One mutation, index 0 (even) → targets `first`; `second` must stay at its own creation-time value.
        #expect(text.contains("store.updateNote(plant: first, note: \"更新済み\")"))
        #expect(!text.contains("store.updateNote(plant: second"))
        #expect(text.contains("#expect(store.plants.count == 2, \"both records are still there, not merged into one\")"))
        #expect(text.contains("#expect(read1?.note == \"更新済み\""))
        #expect(text.contains("#expect(read2?.note == originalSecondNote"))
    }

    /// Two mutation methods, not one — the generator does not assume there is exactly one, the real `Plant`/`Store`
    /// evidence's own shape with `water` and `updateNote`. They alternate targets (index 0 → `first`, index 1 →
    /// `second`), each checked against the *other* record's own creation-time baseline, not a second assigned value.
    @Test func multipleMutationsAlternateWhichRecordTheyTarget() {
        let plan = SwiftDataRoundTripTestSynthesizer.Plan(
            testModule: "App", modelType: "Item", storeType: "Store", creationMethod: "add",
            firstRecordArguments: [("name", "\"A\"")], secondRecordArguments: [("name", "\"B\"")],
            identifyingProperty: "name", firstRecordIdentity: "\"A\"", secondRecordIdentity: "\"B\"",
            readProperty: "items",
            mutations: [.init(method: "rename", recordLabel: "item", property: "label", newValue: "\"renamed\""),
                        .init(method: "retag", recordLabel: "item", property: "tag", newValue: "\"retagged\"")]
        )
        let text = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        // index 0 (rename/label) targets `first`.
        #expect(text.contains("store.rename(item: first, label: \"renamed\")"))
        #expect(!text.contains("store.rename(item: second"))
        #expect(text.contains("#expect(read1?.label == \"renamed\""))
        #expect(text.contains("#expect(read2?.label == originalSecondLabel"))
        // index 1 (retag/tag) targets `second`.
        #expect(text.contains("store.retag(item: second, tag: \"retagged\")"))
        #expect(!text.contains("store.retag(item: first"))
        #expect(text.contains("#expect(read2?.tag == \"retagged\""))
        #expect(text.contains("#expect(read1?.tag == originalFirstTag"))
    }

    /// 2026-12-26 (監督 instruction「water()のDate型変更を含める」): `plan(testModule:modelSource:)` now also finds
    /// `water(plant:)` — it changes `lastWatered`, a `Date`, which an earlier round of this prototype excluded on
    /// purpose because only `String` properties were recognized as mutation targets (`RESULTS.md`第15節). `add` as
    /// the creation method (not `water`/`updateNote`, whose parameter lists name `Plant` itself), both `water` and
    /// `updateNote` as mutation methods (in source order), `name` as the identifying property, `plants` as the
    /// read property. An earlier version of this extraction had a real bug here — the condition meant to exclude a
    /// func whose own parameter is the model type instead matched by coincidence on `add`'s `name:` parameter
    /// label, so `add` itself was never recognized as a creation method at all; this test both documents the
    /// correct, fixed behavior and would have caught that regression.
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
        #expect(plan.mutations.map(\.method) == ["water", "updateNote"])
        #expect(plan.mutations[0].recordLabel == "plant" && plan.mutations[0].property == "lastWatered")
        // `water(plant:)` takes no value parameter at all (it always writes its own `Date()`); the generated test
        // must call it bare and check "changed from baseline", not assert a chosen literal it has no way to force.
        #expect(plan.mutations[0].newValue == nil)
        #expect(plan.mutations[1].recordLabel == "plant" && plan.mutations[1].property == "note")
        #expect(plan.mutations[1].newValue == "\"updated\"")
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

    // MARK: - Date-typed mutations (2026-12-26, 監督 instruction「water()のDate型変更を含める」)
    //
    // 証拠フォルダの実`Plant`/`Store`は `note: String` と `lastWatered: Date` の両方を変更メソッド経由で持つ
    // (`water(plant:)`/`updateNote(plant:note:)`) — Date支援の対象は実証拠そのもの、合成フィクスチャではない。

    /// A model whose *only* mutable, non-identifying property is `Date` (no `String` mutation exists at all) is
    /// still resolved — Date support is not merely "also accept Date when a String mutation already exists".
    @Test func aModelWithOnlyADateMutationIsStillResolved() throws {
        let text = """
        @Model
        final class Visit {
            var place: String
            var visitedAt: Date
        }
        final class VisitStore {
            var visits: [Visit] { [] }
            func add(place: String) { let visit = Visit(); _ = visit }
            func revisit(visit: Visit, visitedAt: Date) { visit.visitedAt = visitedAt }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["revisit"])
        #expect(plan.mutations[0].property == "visitedAt")
        #expect(plan.mutations[0].newValue == "Date(timeIntervalSince1970: 1_700_000_001)")
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        // No live clock anywhere in the generated source — a fixed literal only (監督 instruction「時刻比較は
        // 実行時刻依存で不安定にならない形に」).
        #expect(!generated.contains("Date()") && !generated.contains(".now"))
        #expect(generated.contains("Date(timeIntervalSince1970: 1_700_000_001)"))
    }

    /// The real `water(plant:)` shape: the mutation method takes no parameter for the value it changes at all (its
    /// body always writes its own `Date()`), so no call-time literal is possible — the generated test must still
    /// catch the defect, by calling the method bare and checking the property *changed* from its own captured
    /// creation-time baseline, never by comparing against a live `Date()` evaluated at assertion time.
    @Test func aParameterlessMutationIsCalledBareAndCheckedAgainstItsOwnBaseline() throws {
        let text = """
        @Model
        final class Plant {
            var name: String
            var lastWatered: Date
        }
        final class Store {
            var plants: [Plant] { [] }
            func add(name: String) { let plant = Plant(); _ = plant }
            func water(plant: Plant) { plant.lastWatered = Date() }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["water"])
        #expect(plan.mutations[0].property == "lastWatered")
        #expect(plan.mutations[0].newValue == nil)
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        // No parameter passed — `water(plant: first)`, never `water(plant: first, lastWatered: ...)` (the real
        // method would not even compile against the latter: it has no such parameter).
        #expect(generated.contains("store.water(plant: first)"))
        #expect(!generated.contains("lastWatered:"))
        #expect(generated.contains("let originalFirstLastWatered = first.lastWatered"))
        #expect(generated.contains("#expect(read1?.lastWatered != originalFirstLastWatered"))
        #expect(generated.contains("#expect(read2?.lastWatered == originalSecondLastWatered"))
        #expect(!generated.contains("Date()") && !generated.contains(".now"))
    }

    /// An unsupported property type (`UUID` — still not in `PropertyKind` even after Int/Bool were added) is not
    /// guessed at: a mutation method whose only assignment is to such a property is skipped — fail-closed for
    /// that one mutation, without blocking a *different*, supported mutation method the same model also has
    /// (監督 instruction「未対応型は…その変更だけ除外し、他の検証を巻き込まない」).
    @Test func anUnsupportedPropertyTypeIsSkippedWithoutBlockingASupportedOne() throws {
        let text = """
        @Model
        final class Counter {
            var name: String
            var label: String = ""
            var token: UUID
        }
        final class CounterStore {
            var counters: [Counter] { [] }
            func add(name: String) { let counter = Counter(); _ = counter }
            func retoken(counter: Counter, token: UUID) { counter.token = token }
            func relabel(counter: Counter, label: String) { counter.label = label }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        // `retoken` (UUID-only) is excluded; `relabel` (String) is still found.
        #expect(plan.mutations.map(\.method) == ["relabel"])
    }

    /// A model whose *only* mutation method touches an unsupported type resolves to no mutations at all, and the
    /// whole model is therefore left unresolved (`plan` needs at least one mutation) — fail-closed at the model
    /// level only when nothing else is left to test, never papering over it with a guess.
    @Test func aModelWithOnlyAnUnsupportedMutationIsNotResolvedAtAll() {
        let text = """
        @Model
        final class Counter {
            var label: String
            var token: UUID
        }
        final class CounterStore {
            var counters: [Counter] { [] }
            func add(label: String) { let counter = Counter(); _ = counter }
            func retoken(counter: Counter, token: UUID) { counter.token = token }
        }
        """
        #expect(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text) == nil)
    }

    // MARK: - Int/Bool mutations (2026-12-26, 監督 instruction「Int/Bool等へ広げる場合は…赤→緑を確認できる型
    // だけに限る」)
    //
    // 証拠フォルダ68件を全件探索したが、ミューテーション可能な(変更メソッドが実際に書き換える)Int・Bool型の
    // 実プロパティは1件も見つからなかった: 実在する`Int`(`interval`)は作成時にしか設定されず、`Bool`のヒット
    // は全て同一の算出プロパティ`isOverdue: Bool { daysUntilNext < 0 }`(保存されない、計算結果)だった。
    // そのため、以下のテストは**合成フィクスチャ**であり、実証拠ではない(`RESULTS.md`第20節に明記)。

    /// Int: a synthetic fixture, no real evidence project has a store method that mutates a stored `Int` property.
    @Test func anIntMutationIsResolvedFromASyntheticFixture() throws {
        let text = """
        @Model
        final class Counter {
            var name: String
            var count: Int = 0
        }
        final class CounterStore {
            var counters: [Counter] { [] }
            func add(name: String) { let counter = Counter(); _ = counter }
            func setCount(counter: Counter, count: Int) { counter.count = count }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["setCount"])
        #expect(plan.mutations[0].property == "count")
        #expect(plan.mutations[0].newValue == "42")
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(generated.contains("store.setCount(counter: first, count: 42)"))
        #expect(generated.contains("#expect(read1?.count == 42"))
    }

    /// Bool: a synthetic fixture, same reason — no real evidence project mutates a *stored* `Bool`.
    @Test func aBoolMutationIsResolvedFromASyntheticFixture() throws {
        let text = """
        @Model
        final class Task {
            var name: String
            var isDone: Bool = false
        }
        final class TaskStore {
            var tasks: [Task] { [] }
            func add(name: String) { let task = Task(); _ = task }
            func setDone(task: Task, isDone: Bool) { task.isDone = isDone }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["setDone"])
        #expect(plan.mutations[0].property == "isDone")
        #expect(plan.mutations[0].newValue == "true")
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(generated.contains("store.setDone(task: first, isDone: true)"))
        #expect(generated.contains("#expect(read1?.isDone == true"))
    }

    /// All four supported types together, each with its own mutation method on the same model, alternate targets
    /// in source order exactly as String/Date already do — Int/Bool do not need any special-cased handling.
    @Test func allFourSupportedTypesResolveTogetherOnOneModel() throws {
        let text = """
        @Model
        final class Item {
            var name: String
            var detail: String = ""
            var dueAt: Date = Date()
            var count: Int = 0
            var isDone: Bool = false
        }
        final class ItemStore {
            var items: [Item] { [] }
            func add(name: String) { let item = Item(); _ = item }
            func setDetail(item: Item, detail: String) { item.detail = detail }
            func reschedule(item: Item, dueAt: Date) { item.dueAt = dueAt }
            func setCount(item: Item, count: Int) { item.count = count }
            func setDone(item: Item, isDone: Bool) { item.isDone = isDone }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["setDetail", "reschedule", "setCount", "setDone"])
        #expect(plan.mutations.map(\.newValue) == ["\"updated\"", "Date(timeIntervalSince1970: 1_700_000_001)", "42", "true"])
    }

    // MARK: - Multiple mutation methods changing the same property (2026-12-26, 監督 instruction「候補2の複数
    // メソッド同時変更への対応」)
    //
    // 証拠フォルダ68件を全件探索したが、2つ以上の変更メソッドが同一モデルの同一プロパティを書き換える実例は
    // 1件も見つからなかった(Python AST風の簡易解析で各メソッド本体の代入先プロパティを集計し、1プロパティに
    // 2つ以上のメソッドが対応する行を全件検索、ヒット0件)。このため以下は合成フィクスチャ、実証拠ではない。
    //
    // 対応前の実際の挙動(修正前のコードで直接確認済み、`RESULTS.md`第21節に記録): 2つの方法が同じプロパティを
    // 書き換えると、`plan.mutations`に両方が別エントリとして追加され、`synthesize(_:)`が
    // `let originalFirstDetail = …`を2回生成する(Swiftの再宣言エラー)。加えて、生成されるコードが仮にコンパ
    // イルできたとしても、後から呼ばれる方のメソッドが前のメソッドの結果を上書きし、「変化していないはず」の
    // 判定が誤って失敗する(论理的にも壊れている)。

    /// Two different methods assigning the same property: only the first one found (source order) is kept as a
    /// mutation — consistent with how `identifyingProperty`/`creationMethod` already pick "the first one" — and
    /// the second is simply left out, not guessed at, not merged, not silently miscompiled.
    @Test func whenTwoMethodsAssignTheSamePropertyOnlyTheFirstIsKept() throws {
        let text = """
        @Model
        final class Item {
            var label: String
            var detail: String = ""
        }
        final class Store {
            var items: [Item] { [] }
            func add(label: String) { let item = Item(); _ = item }
            func rename(item: Item, detail: String) { item.detail = detail }
            func relabel2(item: Item, detail: String) { item.detail = detail }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["rename"])
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        // Exactly one baseline declaration per record/property — the confirmed-broken duplicate is gone.
        #expect(generated.components(separatedBy: "let originalFirstDetail").count == 2) // one occurrence
        #expect(generated.components(separatedBy: "let originalSecondDetail").count == 2)
        #expect(!generated.contains("relabel2"))
    }

    /// A method claiming a *different* property is still found even after an earlier property on the same model
    /// was already claimed by a colliding pair — the dedup guard is scoped to one property, not the whole model.
    @Test func aDifferentPropertyIsStillFoundAfterAnEarlierCollision() throws {
        let text = """
        @Model
        final class Item {
            var label: String
            var detail: String = ""
            var note: String = ""
        }
        final class Store {
            var items: [Item] { [] }
            func add(label: String) { let item = Item(); _ = item }
            func rename(item: Item, detail: String) { item.detail = detail }
            func relabel2(item: Item, detail: String) { item.detail = detail }
            func annotate(item: Item, note: String) { item.note = note }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        #expect(plan.mutations.map(\.method) == ["rename", "annotate"])
    }

    /// Real-Simulator-equivalent proof at the unit level: the deduped, single-kept-method generated test still
    /// correctly distinguishes a genuinely broken `rename` from a correctly-fixed one — the dedup guard does not
    /// weaken detection of the method it *does* keep.
    @Test func theKeptMethodStillCatchesItsOwnRealDefectShape() throws {
        let text = """
        @Model
        final class Item {
            var label: String
            var detail: String = ""
        }
        final class Store {
            var items: [Item] { [] }
            func add(label: String) { let item = Item(); _ = item }
            func rename(item: Item, detail: String) { item.detail = detail }
            func relabel2(item: Item, detail: String) { item.detail = detail }
        }
        """
        let plan = try #require(SwiftDataRoundTripTestSynthesizer.plan(testModule: "App", modelSource: text))
        let generated = SwiftDataRoundTripTestSynthesizer.synthesize(plan)
        #expect(generated.contains("store.rename(item: first, detail: \"updated\")"))
        #expect(generated.contains("#expect(read1?.detail == \"updated\""))
        #expect(generated.contains("#expect(read2?.detail == originalSecondDetail"))
    }
}
