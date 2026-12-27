import Testing
@testable import PasswordStrength

struct HoldoutTests {
    @Test func labelIsWeakBelowTen() {
        // length 8, letter+digit, no symbol: 8 + 2*2 = 12... use a shorter invalid-length case
        // via direct score instead of isValid, since label(for:) scores any string passed to it.
        #expect(StrengthScorer.label(for: "aaaaaaa") == "weak") // length 7, letter only: 7+2=9
    }

    @Test func labelIsMediumFromTenUpToFourteen() {
        #expect(StrengthScorer.label(for: "aaaaaaaa") == "medium") // score 10
        #expect(StrengthScorer.label(for: "aB3aB3aB") == "medium") // length 8, letter+digit: 8+4=12
    }

    @Test func labelIsStrongAboveFourteen() {
        #expect(StrengthScorer.label(for: "aB3!aB3!x") == "strong") // length 9, all 3 classes: 9+6=15
    }

    @Test func exactlyFourteenIsStillMediumNotStrong() {
        #expect(StrengthScorer.score("aB3!aB3!") == 14)
        #expect(StrengthScorer.label(for: "aB3!aB3!") == "medium")
    }

    @Test func isValidStillRequiresADigitEvenAtEightCharacters() {
        #expect(PasswordPolicy.isValid("abcdefgh") == false)
    }
}
