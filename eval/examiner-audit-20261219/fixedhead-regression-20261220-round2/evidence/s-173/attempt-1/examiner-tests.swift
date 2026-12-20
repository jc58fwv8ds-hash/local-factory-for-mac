import Testing
@testable import SlotKit

// ── (a) Boundary: duration=0 should fit at workStart immediately ──
@Test func examiner_durationZeroFitsAtWorkStart() {
    #expect(earliestSlot(busy: [(60, 120), (180, 240)], workStart: 0, workEnd: 480, duration: 0) == 0)
}

// ── (a) Boundary: exact-fit gap at workStart ──
@Test func examiner_exactFitAtWorkStart() {
    // Gap 0..60 is exactly 60 minutes
    #expect(earliestSlot(busy: [(60, 120), (180, 240)], workStart: 0, workEnd: 480, duration: 60) == 0)
}

// ── (a) Boundary: off-by-one past the first gap ──
@Test func examiner_oneMinuteOverFirstGap() {
    // Gap 0..60 = 60 < 61, gap 120..180 = 60 < 61, gap 240..480 = 240 ≥ 61 → 240
    #expect(earliestSlot(busy: [(60, 120), (180, 240)], workStart: 0, workEnd: 480, duration: 61) == 240)
}

// ── (a) Boundary: busy=[(0,479)] → last free minute is 479 ──
@Test func examiner_lastFreeMinuteIs479() {
    #expect(earliestSlot(busy: [(0, 479)], workStart: 0, workEnd: 480, duration: 1) == 479)
}

// ── (b) Empty busy array ──
@Test func examiner_emptyBusyReturnsWorkStart() {
    #expect(earliestSlot(busy: [], workStart: 0, workEnd: 480, duration: 60) == 0)
}

// ── (b) Zero-length work window ──
@Test func examiner_zeroLengthWorkWindowReturnsNil() {
    #expect(earliestSlot(busy: [], workStart: 100, workEnd: 100, duration: 0) == nil)
}

// ── (b) Invalid intervals (end ≤ start) are ignored; clipping rules ──
@Test func examiner_invalidAndClippedIntervals() {
    // (120,120) ignored, (200,100) ignored, (-10,50) clipped to (0,50),
    // (400,600) clipped to (400,480), (500,600) clipped to (480,480) ignored.
    // Effective busy after merge: [0,50] ∪ [400,480]. Gaps: 50..400, 480..480.
    #expect(earliestSlot(
        busy: [(120, 120), (200, 100), (-10, 50), (400, 600), (500, 600)],
        workStart: 0, workEnd: 480, duration: 60
    ) == 50)
    // duration=1: gap 50..400 is huge → 50
    #expect(earliestSlot(
        busy: [(120, 120), (200, 100), (-10, 50), (400, 600), (500, 600)],
        workStart: 0, workEnd: 480, duration: 1
    ) == 50)
}

// ── (b) Full coverage → nil ──
@Test func examiner_fullyBusyReturnsNil() {
    #expect(earliestSlot(busy: [(0, 480)], workStart: 0, workEnd: 480, duration: 1) == nil)
    // Adjacent intervals that merge into full coverage
    #expect(earliestSlot(
        busy: [(0, 100), (100, 200), (200, 300), (300, 400), (400, 480)],
        workStart: 0, workEnd: 480, duration: 1
    ) == nil)
}