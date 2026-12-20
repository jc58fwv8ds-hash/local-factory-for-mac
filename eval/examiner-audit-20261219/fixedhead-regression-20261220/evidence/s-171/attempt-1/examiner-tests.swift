import Testing
@testable import JustifyKit

// (a) Single word that is NOT the last line — padded to width
@Test func examiner_singleWordPaddedToWidth() {
    // Each word exceeds width so each gets its own line;
    // non-last lines are padded to width, last line is not.
    #expect(justify(["abcde", "f", "g"], width: 3) == ["abcde", "f  ", "g"])
    #expect(justify(["hello"], width: 5) == ["hello"])
}

// (a) Width boundary: 0, 1, and negative
@Test func examiner_widthBoundaries() {
    #expect(justify(["aa"], width: 0) == [])
    #expect(justify(["aa"], width: 1) == ["aa"])
    #expect(justify(["aa"], width: -1) == [])
    #expect(justify(["aa"], width: -100) == [])
}

// (b) Empty words with various widths
@Test func examiner_emptyWordsEdgeCases() {
    #expect(justify([], width: 0) == [])
    #expect(justify([], width: 1) == [])
    #expect(justify([], width: 100) == [])
    #expect(justify([], width: -5) == [])
}

// (a) Extra spaces distributed left-to-right across gaps
@Test func examiner_extraSpacesDistributedLeftToRight() {
    // 2 words, 1 gap: 8 - 4 = 4 spaces, no remainder
    #expect(justify(["aa", "bb"], width: 8) == ["aa    bb"])
    // 3 words, 2 gaps: 10 - 6 = 4 spaces → base 2, extra 0 → even
    #expect(justify(["aa", "bb", "cc"], width: 10) == ["aa  bb  cc"])
    // 3 words, 2 gaps: 9 - 6 = 3 spaces → base 1, extra 1 → left gap gets 2
    #expect(justify(["aa", "bb", "cc"], width: 9) == ["aa  bb cc"])
    // 4 words, 3 gaps: 12 - 8 = 4 spaces → base 1, extra 1 → first gap gets 2
    #expect(justify(["a", "b", "c", "d"], width: 12) == ["a  b c d"])
}

// (a) Word exactly equal to width vs one over
@Test func examiner_wordExactlyWidthOrOneOver() {
    #expect(justify(["abc", "d"], width: 3) == ["abc", "d"])
    #expect(justify(["abcd", "e"], width: 3) == ["abcd", "e"])
}

// (c) Two words fitting on one line with extra space
@Test func examiner_twoWordsFitOnOneLine() {
    // "hello world" = 11 chars exactly
    #expect(justify(["hello", "world"], width: 11) == ["hello world"])
    // "a b" = 3 > 2, so each on its own line
    #expect(justify(["a", "b"], width: 2) == ["a ", "b"])
    // "a b" = 3 ≤ 4, fits on one line
    #expect(justify(["a", "b"], width: 4) == ["a  b"])
}

// (c) Multiple lines with mixed content — non-last lines all exactly width
@Test func examiner_multipleLinesAllExactWidth() {
    let result = justify(["a", "b", "c", "d", "e", "f", "g"], width: 3)
    #expect(result == ["a  ", "b  ", "c  ", "d  ", "e  ", "f  ", "g"])
    for line in result.dropLast() {
        #expect(Array(line).count == 3)
    }
}

// (d) Long words that exceed width, each gets its own line
@Test func examiner_longWordsExceedWidth() {
    #expect(justify(["hello", "world"], width: 3) == ["hello", "world"])
    #expect(justify(["ab", "c", "def"], width: 3) == ["ab", "c  ", "def"])
}