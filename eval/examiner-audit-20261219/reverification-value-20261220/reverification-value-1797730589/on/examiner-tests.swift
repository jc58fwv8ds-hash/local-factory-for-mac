import Foundation
import Testing
@testable import JustifyKit

@Test func examiner_justifyTwoWordsSingleGapFitsExactly() throws {
    let result = justify(["aa", "bb"], width: 5)
    let observed = try (result)
    #expect(observed == ["aa bb"])
}


@Test func examiner_justifyWidthZeroReturnsEmpty() throws {
    let result = justify(["aa", "bb"], width: 0)
    let observed = try (result)
    #expect(observed == [])
}

@Test func examiner_justifyNegativeWidthReturnsEmpty() throws {
    let result = justify(["aa", "bb"], width: -3)
    let observed = try (result)
    #expect(observed == [])
}

@Test func examiner_justifyWordLongerThanWidthStaysWhole() throws {
    let result = justify(["abcdefg", "x"], width: 3)
    let observed = try (result)
    #expect(observed == ["abcdefg", "x"])
}


@Test func examiner_justifyAllWordsPreservedInOrder() throws {
    for input in [["a", "b", "c", "d"], ["aa", "bb", "cc", "dd"], ["x"], ["hello", "world"], ["a", "bb", "ccc"]] {
        do {
            let result = try (justify(input, width: 6).joined(separator: " ").replacingOccurrences(of: "  ", with: " "))
            #expect(result == input.joined(separator: " "), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_justifyNonLastLinesHaveExactlyWidthChars() throws {
    for input in [["aa", "bb", "cc", "dd"], ["a", "b", "c", "d"], ["aa", "bb"], ["x", "y", "z", "w", "v"], ["hello", "world", "a"]] {
        do {
            let result = try (justify(input, width: 8).dropLast().allSatisfy { $0.count == 8 })
            #expect(result, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}


@Test func examiner_justifyLastLineIsLeftAligned() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last)
    #expect(observed == "dd")
}


@Test func examiner_justifyWidthOneTwoWords() throws {
    let result = justify(["a", "b"], width: 1)
    let observed = try (result)
    #expect(observed == ["a", "b"])
}

@Test func examiner_justifyWordLongerThanWidthNotSplit() throws {
    let result = justify(["abcde", "f"], width: 3)
    let observed = try (result)
    #expect(observed == ["abcde", "f"])
}


@Test func examiner_counterexampleLastLineNotJustified() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last!)
    #expect(observed == "dd")
}

@Test func examiner_counterexampleLongWordNotSplit() throws {
    let result = justify(["abcdefg", "x"], width: 3)
    let observed = try (result)
    #expect(observed == ["abcdefg", "x"])
}

@Test func examiner_invariantPreservesWordOrder() throws {
    for input in [["hello", "world", "foo"], ["a", "b", "c", "d"], ["x"], ["long", "word", "here"]] {
        do {
            let result = try (justify(input, width: 8).joined(separator: " ").split(separator: " ").map(String.init))
            #expect(input.isEmpty || Array(result.joined(separator: " ").split(separator: " ").map(String.init)) == input, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}


@Test func examiner_singleWordLinePadded() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.first!)
    #expect(observed == "aa bb cc")
}


@Test func examiner_widthZeroReturnsEmpty() throws {
    let result = justify(["a", "b"], width: 0)
    let observed = try (result)
    #expect(observed == [])
}

@Test func examiner_wordsExactlyFitInOneLine() throws {
    let result = justify(["a", "b", "c", "d"], width: 7)
    let observed = try (result)
    #expect(observed == ["a b c d"])
}
