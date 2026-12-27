/// The individual character-class checks a password can satisfy.
public enum PasswordRules {
    public static func hasLetter(_ password: String) -> Bool {
        password.contains { $0.isLetter }
    }

    public static func hasDigit(_ password: String) -> Bool {
        password.contains { $0.isNumber }
    }

    public static func hasSymbol(_ password: String) -> Bool {
        password.contains { !$0.isLetter && !$0.isNumber }
    }
}
