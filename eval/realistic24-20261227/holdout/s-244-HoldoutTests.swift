import Testing
@testable import RegionResolver

struct HoldoutTests {
    // Which default region a missing-region config gets is the ambiguous point
    // (a fixed fallback constant, or inheriting the nearest preceding explicit
    // region). Either is accepted, but it must be applied consistently to every
    // missing-region config in the same call, and must never be empty/missing.
    @Test func twoMissingRegionConfigsAfterTheSameExplicitRegionGetTheSameValue() {
        let configs = [
            ServerConfig(name: "a", region: "eu-west-1"),
            ServerConfig(name: "b", region: nil),
            ServerConfig(name: "c", region: nil)
        ]
        let result = RegionResolver.resolve(configs)
        #expect(result["b"] != nil && result["b"] != "")
        #expect(result["c"] != nil && result["c"] != "")
        #expect(result["b"] == result["c"])
    }

    @Test func noConfigIsEverSilentlyDroppedFromTheResult() {
        let configs = [
            ServerConfig(name: "a", region: nil),
            ServerConfig(name: "b", region: "ap-south-1"),
            ServerConfig(name: "c", region: nil)
        ]
        #expect(RegionResolver.resolve(configs).keys.sorted() == ["a", "b", "c"])
    }

    @Test func anEmptyConfigListNeverCrashes() {
        #expect(RegionResolver.resolve([]).isEmpty)
    }
}
