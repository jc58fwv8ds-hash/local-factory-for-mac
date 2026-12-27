public enum ValidationResult: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

public enum RouteValidator {
    // BUG: never checks insurance at all -- always approves.
    public static func validate(item: Item, carrier: Carrier) -> ValidationResult {
        .approved
    }
}
