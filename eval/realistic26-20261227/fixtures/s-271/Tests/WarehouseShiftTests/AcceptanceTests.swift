import Testing
@testable import WarehouseShift

struct AcceptanceTests {
    @Test func releasingAShiftWithAWaitingSubstituteAssignsThatSubstitute() {
        var scheduler = ShiftScheduler(
            board: ShiftBoard(assignment: ["S1": Worker(id: "alice")]), substitutes: SubstituteQueue())
        scheduler.requestSubstitute(shiftID: "S1", worker: Worker(id: "bob"))
        scheduler.releaseShift(shiftID: "S1")
        #expect(scheduler.board.assignedWorker(for: "S1") == Worker(id: "bob"))
    }

    @Test func releasingAShiftWithNoWaitingSubstituteGoesBackToOpen() {
        var scheduler = ShiftScheduler(
            board: ShiftBoard(assignment: ["S1": Worker(id: "alice")]), substitutes: SubstituteQueue())
        scheduler.releaseShift(shiftID: "S1")
        #expect(scheduler.board.assignedWorker(for: "S1") == nil)
    }

    @Test func statusShowsWaitingCountWhenSomeoneIsWaiting() {
        var scheduler = ShiftScheduler(
            board: ShiftBoard(assignment: ["S1": Worker(id: "alice")]), substitutes: SubstituteQueue())
        scheduler.requestSubstitute(shiftID: "S1", worker: Worker(id: "bob"))
        #expect(scheduler.board.status(for: "S1", substitutes: scheduler.substitutes) == "勤務中（alice）・1人待ち")
    }
}
