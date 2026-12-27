import Testing
@testable import PermissionSet

struct HoldoutTests {
    @Test func reGrantingAnEarlierRoleDoesNotMoveItLaterInGrantOrder() {
        let set = PermissionSet()
        set.grant("editor")
        set.grant("admin")
        set.grant("editor") // re-grant: must stay in its original position
        #expect(set.grantOrder() == ["editor", "admin"])
        #expect(set.count() == 2)
    }

    @Test func noGrantsAtAllMeansEmptyOrderAndZeroCount() {
        let set = PermissionSet()
        #expect(set.grantOrder().isEmpty)
        #expect(set.count() == 0)
    }

    @Test func manyDuplicateGrantsOfTheSameRoleStillCountOnceAndStayFirst() {
        let set = PermissionSet()
        set.grant("a")
        for _ in 0..<5 { set.grant("a") }
        set.grant("b")
        #expect(set.grantOrder() == ["a", "b"])
        #expect(set.count() == 2)
    }
}
