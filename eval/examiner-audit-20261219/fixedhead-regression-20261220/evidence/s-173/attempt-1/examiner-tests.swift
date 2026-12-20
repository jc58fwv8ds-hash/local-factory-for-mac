import Foundation
import Testing
@testable import SlotKit



@Test func examiner_EmptyBusyArrayFullDuration() throws {
    let observed = try (earliestSlot(busy: [], workStart: 0, workEnd: 480, duration: 480))
    #expect(observed == 0)
}



@Test func examiner_FullyOccupiedReturnsNil() throws {
    let observed = try (earliestSlot(busy: [(0, 480)], workStart: 0, workEnd: 480, duration: 1))
    #expect(observed == nil)
}





@Test func examiner_clampedNegativeStartAndBeyondEnd() throws {
    let busy: [(Int, Int)] = [(-10, 50), (200, 500)]
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 50
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == 50)
}

@Test func examiner_counterexampleDurationZeroFullyBusy() throws {
    let busy: [(Int, Int)] = [(0, 480)]
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 0
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == 0)
}

@Test func examiner_counterexampleEmptyBusyFullDuration() throws {
    let busy: [(Int, Int)] = []
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 480
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == 0)
}

@Test func examiner_counterexampleSlotAtExactEndOfGap() throws {
    let busy: [(Int, Int)] = [(0, 479)]
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 1
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == 479)
}

@Test func examiner_fullyClampedSingleInterval() throws {
    let busy: [(Int, Int)] = [(0, 600)]
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 1
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == nil)
}

@Test func examiner_invalidIntervalEndBeforeStart() throws {
    let busy: [(Int, Int)] = [(120, 60)]
    let workStart: Int = 0
    let workEnd: Int = 480
    let duration: Int = 10
    let observed = try (earliestSlot(busy: busy, workStart: workStart, workEnd: workEnd, duration: duration))
    #expect(observed == 0)
}


