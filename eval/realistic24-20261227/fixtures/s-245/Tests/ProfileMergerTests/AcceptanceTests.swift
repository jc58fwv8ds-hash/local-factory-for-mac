import Testing
@testable import ProfileMerger

struct AcceptanceTests {
    @Test func aFieldUniqueToAIsPreserved() {
        let a = Profile(fields: ["onlyA": "x"])
        let b = Profile(fields: [:])
        #expect(ProfileMerger.merge(a, b).fields["onlyA"] == "x")
    }

    @Test func aFieldUniqueToBIsPreserved() {
        let a = Profile(fields: [:])
        let b = Profile(fields: ["onlyB": "y"])
        #expect(ProfileMerger.merge(a, b).fields["onlyB"] == "y")
    }

    @Test func mergingTwoEmptyProfilesDoesNotCrash() {
        let result = ProfileMerger.merge(Profile(fields: [:]), Profile(fields: [:]))
        #expect(result.fields.isEmpty)
    }
}
