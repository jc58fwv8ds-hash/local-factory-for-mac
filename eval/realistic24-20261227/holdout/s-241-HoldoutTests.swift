import Testing
@testable import TagMatcher

struct HoldoutTests {
    // Case-sensitivity is the ambiguous point. Either interpretation (case-sensitive
    // exact match, or case-insensitive match) is accepted, but the two probe items
    // (both uppercase-mismatched the same way) must be treated the SAME way.
    @Test func caseMismatchedTagsAreTreatedConsistently() {
        let c = Item(name: "C", tags: ["URGENT"])
        let d = Item(name: "D", tags: ["URGENT", "other"])
        let result = TagMatcher.filter([c, d], query: "urgent").map { $0.name }
        let cIncluded = result.contains("C")
        let dIncluded = result.contains("D")
        #expect(cIncluded == dIncluded)
    }

    @Test func unrelatedItemsAreNeverIncludedRegardlessOfInterpretation() {
        let e = Item(name: "E", tags: ["completely-unrelated"])
        #expect(!TagMatcher.filter([e], query: "urgent").map { $0.name }.contains("E"))
    }

    @Test func filterNeverJustReturnsEveryItemRegardlessOfQuery() {
        let a = Item(name: "A", tags: ["urgent"])
        let b = Item(name: "B", tags: ["totally-unrelated"])
        let result = TagMatcher.filter([a, b], query: "urgent").map { $0.name }
        #expect(result != ["A", "B"])
    }

    @Test func originalRelativeOrderIsPreservedAmongMatches() {
        let a = Item(name: "A", tags: ["urgent"])
        let b = Item(name: "B", tags: ["urgent"])
        let c = Item(name: "C", tags: ["urgent"])
        #expect(TagMatcher.filter([a, b, c], query: "urgent").map { $0.name } == ["A", "B", "C"])
    }
}
