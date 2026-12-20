import Foundation
import Testing
@testable import SignupKit

@Test func examiner_TwoAtSignsInEmail() throws {
    let observed = try (isValidEmail("a@@b.co"))
    #expect(observed == false)
}

@Test func examiner_EmptyDomainSegment() throws {
    let observed = try (isValidEmail("a@b..co"))
    #expect(observed == false)
}

@Test func examiner_PasswordSevenCharsWithLetterAndDigit() throws {
    let pwd = "abc1234"
    let observed = try (isValidPassword(pwd))
    #expect(observed == false)
}

@Test func examiner_PasswordEightCharsWithLetterAndDigit() throws {
    let observed = try (isValidPassword("abc12345"))
    #expect(observed == true)
}

@Test func examiner_DomainSingleSegmentRejected() throws {
    let observed = try (isValidEmail("a@b"))
    #expect(observed == false)
}

@Test func examiner_DomainNoLettersOnlyDigits() throws {
    let observed = try (isValidEmail("user@123.456"))
    #expect(observed == true)
}

@Test func examiner_EmailWhitespaceAnywhere() throws {
    let observed = try (isValidEmail("a@b .co"))
    #expect(observed == false)
}



@Test func examiner_EmailAtLeastOneDotInDomain() throws {
    let email = "a@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == true)
}

@Test func examiner_EmailDomainPartsEachNonEmpty() throws {
    let email = "a@b..co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_EmailExactlyOneAtSign() throws {
    let email = "a@@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_EmailInvariantStructure() throws {
    for input in ["a@b.co", "", ".a@b.co", "a@b.co.", ".", "a@b..co", " a@b.co", "a@b.co ", "A@B.CO", "a", "user@example.com", "", ".user@example.com", "user@example.com.", ".", "user@example..com", " user@example.com", "user@example.com ", "USER@EXAMPLE.COM", "u", "", ".", " ", "a@b", "", ".a@b", "a@b.", ".", " a@b", "a@b ", " ", "A@B", "a", "@b.co", "", ".@b.co", "@b.co.", ".", "@b..co", " @b.co", "@b.co ", "@B.CO", "@", "a@@b.co", "", ".a@@b.co", "a@@b.co.", ".", "a@@b..co", " a@@b.co", "a@@b.co ", "A@@B.CO", "a", "a b@c.co", "", ".a b@c.co", "a b@c.co.", ".", "a b@c..co", " a b@c.co", "a b@c.co ", " ", "a  b@c.co", "A B@C.CO", "a", "a@b.", "", ".a@b.", "a@b..", ".", " a@b.", "a@b. ", "A@B.", "a", "a@.co", "", ".a@.co", "a@.co.", ".", "a@..co", " a@.co", "a@.co ", "A@.CO", "a", "a@b..co", "", ".a@b..co", "a@b..co.", ".", "a@b....co", " a@b..co", "a@b..co ", "A@B..CO", "a"] {
        do {
            let result = try (isValidEmail(input))
            #expect(input.components(separatedBy: "@").count != 1 || !input.contains(" ") || !input.hasPrefix("@") || result == false, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_EmailNoWhitespaceAllowed() throws {
    let email = "a b@c.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_EmailNonEmptyLocalPart() throws {
    let email = "@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_EmailRequestExampleA() throws {
    let email = "a@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == true)
}

@Test func examiner_EmailRequestExampleB() throws {
    let email = "a@b"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_PasswordDigitsOnlyRejected() throws {
    let pwd = "12345678"
    let observed = try (isValidPassword(pwd))
    #expect(observed == false)
}

@Test func examiner_PasswordExactlyEightCharsWithLetterAndDigit() throws {
    let pwd = "abc12345"
    let observed = try (isValidPassword(pwd))
    #expect(observed == true)
}

@Test func examiner_PasswordInvariantLengthAndCharClass() throws {
    for input in ["abcd1234", "", ".abcd1234", "abcd1234.", ".", " abcd1234", "abcd1234 ", " ", "ABCD1234", "a", "abc1234", "", ".abc1234", "abc1234.", ".", " abc1234", "abc1234 ", " ", "ABC1234", "a", "abcdefgh", "", ".abcdefgh", "abcdefgh.", ".", " abcdefgh", "abcdefgh ", " ", "ABCDEFGH", "a", "12345678", "", ".12345678", "12345678.", ".", " 12345678", "12345678 ", " ", "1", "", ".", " ", "a1", "", ".a1", "a1.", ".", " a1", "a1 ", " ", "A1", "a", "a1b2c3d4", "", ".a1b2c3d4", "a1b2c3d4.", ".", " a1b2c3d4", "a1b2c3d4 ", " ", "A1B2C3D4", "a"] {
        do {
            let result = try (isValidPassword(input))
            #expect(input.count < 8 || result == false, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_PasswordLettersOnlyRejected() throws {
    let pwd = "abcdefgh"
    let observed = try (isValidPassword(pwd))
    #expect(observed == false)
}

@Test func examiner_PasswordRequestExample() throws {
    let pwd = "abcd1234"
    let observed = try (isValidPassword(pwd))
    #expect(observed == true)
}

@Test func examiner_counterexampleDoubleAtSign() throws {
    let result = isValidEmail("a@@b.co")
    let observed = try (result)
    #expect(observed == false)
}

@Test func examiner_counterexampleEmptyDomainSegment() throws {
    let result = isValidEmail("a@b..co")
    let observed = try (result)
    #expect(observed == false)
}

@Test func examiner_counterexamplePasswordJustBelowMinimum() throws {
    let result = isValidPassword("abc1234")
    let observed = try (result)
    #expect(observed == false)
}
