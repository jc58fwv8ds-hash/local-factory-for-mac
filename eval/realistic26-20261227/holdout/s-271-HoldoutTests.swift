import Testing
@testable import WarehouseShift

struct HoldoutTests {
    @Test func releasingAnUnassignedShiftWithAWaitingSubstituteDoesNothingAndKeepsThemWaiting() {
        var scheduler = ShiftScheduler(board: ShiftBoard(), substitutes: SubstituteQueue())
        scheduler.requestSubstitute(shiftID: "S1", worker: Worker(id: "bob"))
        scheduler.releaseShift(shiftID: "S1")
        #expect(scheduler.board.assignedWorker(for: "S1") == nil)
        #expect(scheduler.substitutes.waitCount(for: "S1") == 1)
    }

    @Test func multipleSubstitutesAreAssignedInFIFOOrderAcrossSuccessiveReleases() {
        var scheduler = ShiftScheduler(
            board: ShiftBoard(assignment: ["S1": Worker(id: "alice")]), substitutes: SubstituteQueue())
        scheduler.requestSubstitute(shiftID: "S1", worker: Worker(id: "bob"))
        scheduler.requestSubstitute(shiftID: "S1", worker: Worker(id: "carol"))
        scheduler.releaseShift(shiftID: "S1")
        #expect(scheduler.board.assignedWorker(for: "S1") == Worker(id: "bob"))
        #expect(scheduler.substitutes.waitCount(for: "S1") == 1)
        scheduler.releaseShift(shiftID: "S1")
        #expect(scheduler.board.assignedWorker(for: "S1") == Worker(id: "carol"))
        #expect(scheduler.substitutes.waitCount(for: "S1") == 0)
    }

    @Test func statusWithNoWaitersOmitsTheWaitingSuffix() {
        let board = ShiftBoard(assignment: ["S1": Worker(id: "alice")])
        #expect(board.status(for: "S1", substitutes: SubstituteQueue()) == "勤務中（alice）")
    }

    @Test func scheduleSummaryStaffedCountIsUnaffectedByTheFix() {
        let board = ShiftBoard(assignment: ["S1": Worker(id: "alice")])
        #expect(ScheduleSummary.staffedCount(["S1", "S2"], board: board) == 1)
    }
}
