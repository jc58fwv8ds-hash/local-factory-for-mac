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
            testModule: "ShokubutsuMizuyariKanriSuru4", storeType: "Store", creationMethod: "add",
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
            testModule: "App", storeType: "Store", creationMethod: "add",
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
}
