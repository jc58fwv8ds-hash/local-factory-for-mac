import Foundation
import Testing
@testable import SignupKit

@Test func examiner_MultipleAtSignsRejected() throws {
    let observed = try (isValidEmail("a@b@c.co"))
    #expect(observed == false)
}

@Test func examiner_EmailWithSpaceRejected() throws {
    let email = "a b@c.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_PasswordExactlyEightWithLetterAndDigit() throws {
    let observed = try (isValidPassword("ab123456"))
    #expect(observed == true)
}

@Test func examiner_PasswordSevenCharsWithLetterAndDigit() throws {
    let observed = try (isValidPassword("ab12345"))
    #expect(observed == false)
}

@Test func examiner_DomainSinglePartRejected() throws {
    let observed = try (isValidEmail("a@b"))
    #expect(observed == false)
}

@Test func examiner_EmailAtSignAtStart() throws {
    let observed = try (isValidEmail("@b.co"))
    #expect(observed == false)
}

@Test func examiner_EmailDomainEndsWithDot() throws {
    let observed = try (isValidEmail("a@b.co."))
    #expect(observed == false)
}



@Test func examiner_DomainWithExactlyTwoDotSeparatedParts() throws {
    let email = "a@b.c"
    let observed = try (isValidEmail(email))
    #expect(observed == true)
}

@Test func examiner_DomainWithThreeDotSeparatedParts() throws {
    let email = "a@b.co.jp"
    let observed = try (isValidEmail(email))
    #expect(observed == true)
}

@Test func examiner_DottedDomainLocalPartBeforeChange() throws {
    let email = "a@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == true)
}

@Test func examiner_EmptyDomainFirstPartRejected() throws {
    let email = "a@.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_EmptyEmailAndEmptyPasswordRejected() throws {
    let emptyEmail = ""
    let emptyPassword = ""
    let observed = try (isValidEmail(emptyEmail))
    #expect(observed == false)
}

@Test func examiner_EmptyEmailAndEmptyPasswordRejected2() throws {
    let emptyEmail = ""
    let emptyPassword = ""
    let observed = try (isValidPassword(emptyPassword))
    #expect(observed == false)
}

@Test func examiner_ExactlyOneAtSignRequired() throws {
    let email = "a@@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_PasswordExactlyEightCharsWithLetterAndDigit() throws {
    let password = "abcd1234"
    let observed = try (isValidPassword(password))
    #expect(observed == true)
}

@Test func examiner_PasswordNineCharsWithLetterAndDigit() throws {
    let password = "abcde1234"
    let observed = try (isValidPassword(password))
    #expect(observed == true)
}

@Test func examiner_PasswordWithTabCharacterRejected() throws {
    let email = "a\t@b.co"
    let observed = try (isValidEmail(email))
    #expect(observed == false)
}

@Test func examiner_ValidEmailInvariant() throws {
    for input in ["a@b.co", "", ".a@b.co", "a@b.co.", ".", "a@b..co", " a@b.co", "a@b.co ", "A@B.CO", "a", "", ".", " ", "@b.co", "", ".@b.co", "@b.co.", ".", "@b..co", " @b.co", "@b.co ", "@B.CO", "@", "a@.co", "", ".a@.co", "a@.co.", ".", "a@..co", " a@.co", "a@.co ", "A@.CO", "a", "a@b.", "", ".a@b.", "a@b..", ".", " a@b.", "a@b. ", "A@B.", "a", "a@b", "", ".a@b", "a@b.", ".", " a@b", "a@b ", " ", "A@B", "a", "a@b.co.jp", "", ".a@b.co.jp", "a@b.co.jp.", ".", "a@b..co..jp", " a@b.co.jp", "a@b.co.jp ", "A@B.CO.JP", "a", "a b@c.co", "", ".a b@c.co", "a b@c.co.", ".", "a b@c..co", " a b@c.co", "a b@c.co ", " ", "a  b@c.co", "A B@C.CO", "a", "a@@b.co", "", ".a@@b.co", "a@@b.co.", ".", "a@@b..co", " a@@b.co", "a@@b.co ", "A@@B.CO", "a"] {
        do {
            let result = try (isValidEmail(input))
            #expect(result == false || (input.components(separatedBy: "@").count == 2 && !input.contains(" ") && input.components(separatedBy: "@")[0].isEmpty == false && input.components(separatedBy: "@")[1].components(separatedBy: ".").count >= 2 && input.components(separatedBy: "@")[1].components(separatedBy: ".").allSatisfy { !$0.isEmpty }), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_ValidPasswordInvariant() throws {
    for input in ["abcd1234", "", ".abcd1234", "abcd1234.", ".", " abcd1234", "abcd1234 ", " ", "ABCD1234", "a", "", ".", " ", "abcdefgh", "", ".abcdefgh", "abcdefgh.", ".", " abcdefgh", "abcdefgh ", " ", "ABCDEFGH", "a", "12345678", "", ".12345678", "12345678.", ".", " 12345678", "12345678 ", " ", "1", "abcd123", "", ".abcd123", "abcd123.", ".", " abcd123", "abcd123 ", " ", "ABCD123", "a", "abcd1234", "", ".abcd1234", "abcd1234.", ".", " abcd1234", "abcd1234 ", " ", "ABCD1234", "a", "a1b2c3d", "", ".a1b2c3d", "a1b2c3d.", ".", " a1b2c3d", "a1b2c3d ", " ", "A1B2C3D", "a", "abcde12345", "", ".abcde12345", "abcde12345.", ".", " abcde12345", "abcde12345 ", " ", "ABCDE12345", "a"] {
        do {
            let result = try (isValidPassword(input))
            #expect(result == false || (input.count >= 8 && input.contains(where: { $0.isLetter }) && input.contains(where: { $0.isNumber })), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}








