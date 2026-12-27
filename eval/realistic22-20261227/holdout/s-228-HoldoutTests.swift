import Testing
@testable import ConfigPipeline

struct HoldoutTests {
    @Test func validateReportsNoMissingKeysWhenAllArePresent() {
        #expect(ConfigPipeline.validate(["a": "1", "b": "2"], requiredKeys: ["a", "b"]) == [])
    }

    @Test func mergeOverrideWinsForSharedKeys() {
        let base = ["a": "1", "b": "2"]
        let override = ["b": "20"]
        #expect(ConfigPipeline.merge(base: base, override: override) == ["a": "1", "b": "20"])
    }

    @Test func mergeRejectsAnOverrideKeyNotPresentInBase() {
        let base = ["a": "1"]
        let override = ["z": "9"]
        #expect(ConfigPipeline.merge(base: base, override: override) == nil)
    }

    @Test func mergeWithAnEmptyOverrideReturnsBaseUnchanged() {
        #expect(ConfigPipeline.merge(base: ["a": "1"], override: [:]) == ["a": "1"])
    }

    @Test func parseThenMergeRoundTripsThroughTrimmedKeys() {
        let base = ConfigPipeline.parse("name = bob\nage = 30")
        let override = ConfigPipeline.parse("age = 31")
        #expect(ConfigPipeline.merge(base: base, override: override) == ["name": "bob", "age": "31"])
    }
}
