/// Whether a password meets the minimum acceptable bar at all (before scoring its strength).
public enum PasswordPolicy {
    /// BUG: never checks length at all -- a 2-character password with a letter and digit passes.
    public static func isValid(_ password: String) -> Bool {
        PasswordRules.hasLetter(password) && PasswordRules.hasDigit(password)
    }
}
