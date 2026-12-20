import Foundation
import Testing
@testable import JustifyKit


@Test func examiner_lastLineIsLeftAligned() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last!)
    #expect(observed == "dd")
}


@Test func examiner_widthLessThanOneReturnsEmpty() throws {
    let result = justify(["aa", "bb"], width: 0)
    let observed = try (result.isEmpty)
    #expect(observed == true)
}

@Test func examiner_negativeWidthReturnsEmpty() throws {
    let result = justify(["aa"], width: -3)
    let observed = try (result.isEmpty)
    #expect(observed == true)
}

@Test func examiner_wordLongerThanWidthStaysOnOwnLine() throws {
    let result = justify(["abcdefg", "x"], width: 5)
    let observed = try (result)
    #expect(observed == ["abcdefg", "x"])
}

@Test func examiner_allWordsFitOnOneJustifiedLine() throws {
    let result = justify(["a", "b", "c", "d"], width: 7)
    let observed = try (result)
    #expect(observed == ["a b c d"])
}

@Test func examiner_allWordsFitOnOneLine() throws {
    let result = justify(["a", "b", "c", "d"], width: 7)
    let observed = try (result)
    #expect(observed == ["a b c d"])
}

@Test func examiner_counterexampleLastLineNotPadded() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last!)
    #expect(observed == "dd")
}



@Test func examiner_emptyWordsReturnsEmpty() throws {
    let result = justify([], width: 10)
    let observed = try (result)
    #expect(observed == [])
}



@Test func examiner_singleWordLastLineLeftAligned() throws {
    let result = justify(["hello"], width: 20)
    let observed = try (result[0])
    #expect(observed == "hello")
}
