import Testing
@testable import ConfigPipeline

struct AcceptanceTests {
    @Test func parseTrimsWhitespaceAroundKeyAndValue() {
        let result = ConfigPipeline.parse("name = bob\n  age =  30 ")
        #expect(result["name"] == "bob")
        #expect(result["age"] == "30")
    }

    @Test func parseSkipsBlankLinesAndLinesWithoutEquals() {
        let result = ConfigPipeline.parse("a=1\n\njustsometext\nb=2")
        #expect(result == ["a": "1", "b": "2"])
    }

    @Test func validateReportsMissingRequiredKeys() {
        let parsed = ["a": "1"]
        #expect(ConfigPipeline.validate(parsed, requiredKeys: ["a", "b", "c"]) == ["b", "c"])
    }
}
