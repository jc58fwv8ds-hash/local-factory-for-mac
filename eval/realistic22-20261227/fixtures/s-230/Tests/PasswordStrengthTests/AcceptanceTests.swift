import Testing
@testable import PasswordStrength

struct AcceptanceTests {
    @Test func aPasswordShorterThanEightCharactersIsNeverValid() {
        #expect(PasswordPolicy.isValid("aB3") == false)
    }

    @Test func anEightCharacterPasswordWithALetterAndDigitIsValid() {
        #expect(PasswordPolicy.isValid("abcdefg1"))
    }

    @Test func scoreCountsEachPresentCharacterClassOnTopOfLength() {
        // length 8, letter+digit+symbol present: 8 + 2*3 = 14
        #expect(StrengthScorer.score("aB3!aB3!") == 14)
        // length 8, letter only: 8 + 2*1 = 10
        #expect(StrengthScorer.score("aaaaaaaa") == 10)
    }
}
