/// Scores a password that has already passed `PasswordPolicy.isValid`.
public enum StrengthScorer {
    /// BUG: only looks at length, ignoring the character-class rules in PasswordRules.swift
    /// entirely, so "aaaaaaaa" scores the same as "aB3!aB3!".
    public static func score(_ password: String) -> Int {
        password.count
    }

    // `label(for:)` does not exist yet.
}
