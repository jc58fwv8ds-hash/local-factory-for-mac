import Foundation
import Testing
@testable import JustifyKit

@Test func examiner_singleWordLastLineLeftAligned() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last!)
    #expect(observed == "dd")
}

@Test func examiner_remainderSpacesDistributedLeftToRight() throws {
    let result = justify(["a", "b", "c", "d"], width: 8)
    let observed = try (result)
    #expect(observed == ["a  b c d"])
}

@Test func examiner_singleWordLinePaddedToWidth() throws {
    let result = justify(["a", "b", "c", "d", "e"], width: 5)
    let observed = try (result.first!)
    #expect(observed == "a    ")
}

@Test func examiner_emptyWordsReturnsEmpty() throws {
    let result = justify([], width: 10)
    let observed = try (result.isEmpty)
    #expect(observed == true)
}

@Test func examiner_widthZeroReturnsEmpty() throws {
    let result = justify(["hello", "world"], width: 0)
    let observed = try (result.isEmpty)
    #expect(observed == true)
}

@Test func examiner_negativeWidthReturnsEmpty() throws {
    let result = justify(["hello", "world"], width: -1)
    let observed = try (result.isEmpty)
    #expect(observed == true)
}

@Test func examiner_longWordNotSplit() throws {
    let result = justify(["abcdefgh", "xy"], width: 5)
    let observed = try (result)
    #expect(observed == ["abcdefgh", "xy"])
}





@Test func examiner_counterexampleLastLineIsLeftAlignedNotJustified() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 8)
    let observed = try (result.last!)
    #expect(observed == "dd")
}

@Test func examiner_counterexampleRemainderDistributedLeftToRight() throws {
    let result = justify(["a", "b", "c", "d"], width: 8)
    let observed = try (result)
    #expect(observed == ["a  b c d"])
}

@Test func examiner_counterexampleSingleWordOnLastLineIsNotPadded() throws {
    let result = justify(["hello"], width: 10)
    let observed = try (result)
    #expect(observed == ["hello"])
}



@Test func examiner_justifyNegativeWidth() throws {
    let result = justify(["aa", "bb"], width: -3)
    let observed = try (result)
    #expect(observed == [])
}

@Test func examiner_justifySingleWordOnLinePaddedExceptLast() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 5)
    let observed = try (result)
    #expect(observed == ["aa   ", "bb   ", "cc   ", "dd"])
}

@Test func examiner_justifyWidthLessThanOne() throws {
    let result = justify(["aa", "bb"], width: 0)
    let observed = try (result)
    #expect(observed == [])
}
