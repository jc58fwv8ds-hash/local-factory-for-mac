public struct Profile: Sendable {
    public let fields: [String: String]
    public init(fields: [String: String]) {
        self.fields = fields
    }
}

public enum ProfileMerger {
    // BUG: drops b entirely, keeps only a's fields.
    public static func merge(_ a: Profile, _ b: Profile) -> Profile {
        Profile(fields: a.fields)
    }
}
