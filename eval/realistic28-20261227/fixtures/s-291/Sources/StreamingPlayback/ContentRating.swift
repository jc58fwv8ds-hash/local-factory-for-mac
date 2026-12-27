public enum ContentRating {
    // BUG: always false -- mature content is never flagged as needing parental consent.
    public static func requiresParentalConsent(for content: Content) -> Bool {
        false
    }
}
