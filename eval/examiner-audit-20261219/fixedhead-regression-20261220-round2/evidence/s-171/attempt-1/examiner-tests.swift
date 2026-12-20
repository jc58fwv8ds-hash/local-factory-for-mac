import Foundation
import Testing
@testable import JustifyKit

@Test func examiner_JustifyFitsOnSingleLine() throws {
    let words = ["a", "b", "c", "d"]
    let observed = try (justify(words, width: 7))
    #expect(observed == ["a b c d"])
}


@Test func examiner_LongWordNotSplit() throws {
    let words = ["abcdefg"]
    let observed = try (justify(words, width: 3))
    #expect(observed == ["abcdefg"])
}

@Test func examiner_ExtraSpacesDistributedLeftToRight() throws {
    let words = ["aa", "bb", "cc", "dd"]
    let observed = try (justify(words, width: 10))
    #expect(observed == ["aa  bb  cc", "dd"])
}

@Test func examiner_WidthOneEachWordOwnLine() throws {
    let words = ["aa", "bb"]
    let observed = try (justify(words, width: 1))
    #expect(observed == ["aa", "bb"])
}

@Test func examiner_NegativeWidthReturnsEmpty() throws {
    let words = ["aa", "bb"]
    let observed = try (justify(words, width: -1))
    #expect(observed == [])
}

@Test func examiner_LastLineNoTrailingPadding() throws {
    let words = ["aa", "bb", "cc", "dd"]
    let observed = try (justify(words, width: 8))
    #expect(observed == ["aa bb cc", "dd"])
}

@Test func examiner_JustifyPreservesWordOrder() throws {
    for input in [["aa", "bb", "cc", "dd"], ["a", "b", "c", "d", "e"], ["x"], ["long", "w"], ["a", "bb", "ccc", "dddd"]] {
        do {
            let result = try (justify(input, width: 8))
            #expect(input.isEmpty || result.joined(separator: " ").split(separator: " ").map(String.init) == input, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_counterexampleAllFitOneLine() throws {
    let result = justify(["a","b","c","d"], width: 7)
    let observed = try (result)
    #expect(observed == ["a b c d"])
}

@Test func examiner_counterexampleEmptyWordsWithWidth() throws {
    let result = justify([], width: 5)
    let observed = try (result)
    #expect(observed == [])
}


@Test func examiner_counterexampleLastLineNotPadded() throws {
    let result = justify(["aa","bb","cc","dd"], width: 8)
    let observed = try (result.last)
    #expect(observed == "dd")
}


@Test func examiner_counterexampleOversizedWordNotSplit() throws {
    let result = justify(["abcdefg"], width: 3)
    let observed = try (result)
    #expect(observed == ["abcdefg"])
}


@Test func examiner_counterexampleWidthZeroWithWords() throws {
    let result = justify(["aa","bb"], width: 0)
    let observed = try (result)
    #expect(observed == [])
}

