import Testing
@testable import RegionResolver

struct AcceptanceTests {
    @Test func everyConfigAppearsInTheResultEvenWithoutARegion() {
        let configs = [
            ServerConfig(name: "a", region: "eu-west-1"),
            ServerConfig(name: "b", region: nil)
        ]
        let result = RegionResolver.resolve(configs)
        #expect(result["a"] != nil)
        #expect(result["b"] != nil)
    }

    @Test func aConfigWithAnExplicitRegionKeepsExactlyThatRegion() {
        let configs = [ServerConfig(name: "a", region: "eu-west-1")]
        #expect(RegionResolver.resolve(configs)["a"] == "eu-west-1")
    }

    @Test func aMissingRegionIsNeverAnEmptyString() {
        let configs = [ServerConfig(name: "a", region: "eu-west-1"), ServerConfig(name: "b", region: nil)]
        #expect(RegionResolver.resolve(configs)["b"] != "")
    }
}
