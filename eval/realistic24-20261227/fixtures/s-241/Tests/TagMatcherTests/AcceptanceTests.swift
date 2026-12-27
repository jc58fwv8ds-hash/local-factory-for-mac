import Testing
@testable import TagMatcher

struct AcceptanceTests {
    @Test func anItemWithAnExactlyMatchingTagIsIncluded() {
        let a = Item(name: "A", tags: ["urgent", "misc"])
        let result = TagMatcher.filter([a], query: "urgent")
        #expect(result.map { $0.name } == ["A"])
    }

    @Test func anItemWithNoRelatedTagAtAllIsExcluded() {
        let a = Item(name: "A", tags: ["urgent"])
        let b = Item(name: "B", tags: ["low", "misc"])
        let result = TagMatcher.filter([a, b], query: "urgent")
        #expect(result.map { $0.name } == ["A"])
    }
}
