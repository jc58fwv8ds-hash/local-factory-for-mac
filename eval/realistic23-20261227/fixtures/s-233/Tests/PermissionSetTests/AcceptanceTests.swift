import Testing
@testable import PermissionSet

struct AcceptanceTests {
    @Test func grantingTheSameRoleTwiceDoesNotDuplicateTheCount() {
        let set = PermissionSet()
        set.grant("admin")
        set.grant("admin")
        #expect(set.count() == 1)
    }

    @Test func grantOrderPreservesTheOrderRolesWereFirstGranted() {
        let set = PermissionSet()
        set.grant("editor")
        set.grant("admin")
        set.grant("viewer")
        #expect(set.grantOrder() == ["editor", "admin", "viewer"])
    }
}
