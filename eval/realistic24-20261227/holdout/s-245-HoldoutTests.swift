import Testing
@testable import ProfileMerger

struct HoldoutTests {
    // Which side wins a conflicting field is the ambiguous point (a-wins or
    // b-wins). Either is accepted, but every conflicting field in one merge call
    // must resolve to the SAME side -- never a mix, and never a value that is
    // neither a's nor b's (e.g. concatenation or a blank).
    @Test func allConflictingFieldsResolveToTheSameConsistentSide() {
        let a = Profile(fields: ["nickname": "Al", "status": "active"])
        let b = Profile(fields: ["nickname": "Albert", "status": "inactive"])
        let result = ProfileMerger.merge(a, b).fields

        let nicknameIsA = result["nickname"] == "Al"
        let nicknameIsB = result["nickname"] == "Albert"
        let statusIsA = result["status"] == "active"
        let statusIsB = result["status"] == "inactive"

        #expect(nicknameIsA || nicknameIsB)
        #expect(statusIsA || statusIsB)
        #expect(nicknameIsA == statusIsA)
        #expect(nicknameIsB == statusIsB)
    }

    @Test func aConflictingValueIsNeverAThirdInventedValue() {
        let a = Profile(fields: ["x": "A"])
        let b = Profile(fields: ["x": "B"])
        let result = ProfileMerger.merge(a, b).fields["x"]
        #expect(result == "A" || result == "B")
    }
}
