/// Tracks which role names a user has been granted.
public final class PermissionSet {
    private var roles: [String] = []

    public init() {}

    /// BUG: does not check for duplicates, so granting the same role twice adds it twice.
    public func grant(_ role: String) {
        roles.append(role)
    }

    public func count() -> Int { roles.count }

    /// The roles in the order they were first granted.
    public func grantOrder() -> [String] { roles }
}
