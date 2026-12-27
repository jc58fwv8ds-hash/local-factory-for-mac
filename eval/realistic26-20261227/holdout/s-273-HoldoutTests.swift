import Testing
@testable import ParkingGarage

struct HoldoutTests {
    @Test func vacatingAnUnoccupiedSpotWithAWaiterDoesNothingAndKeepsThemWaiting() {
        var service = GarageService(board: GarageBoard(capacity: ["P1": .standard]), waitlist: WaitlistQueue())
        service.requestSpot(spotID: "P1", vehicle: Vehicle(plate: "new", size: .compact))
        service.vacate(spotID: "P1")
        #expect(service.board.occupant(of: "P1") == nil)
        #expect(service.waitlist.waitCount(for: "P1") == 1)
    }

    @Test func anOversizedWaiterIsSkippedForATooSmallSpotButSmallerOnesBehindItStillFit() {
        var service = GarageService(
            board: GarageBoard(
                occupant: ["P1": Vehicle(plate: "old", size: .compact)], capacity: ["P1": .compact]),
            waitlist: WaitlistQueue())
        service.requestSpot(spotID: "P1", vehicle: Vehicle(plate: "big", size: .oversized))
        service.requestSpot(spotID: "P1", vehicle: Vehicle(plate: "fits", size: .compact))
        service.vacate(spotID: "P1")
        #expect(service.board.occupant(of: "P1")?.plate == "fits")
        #expect(service.waitlist.waitCount(for: "P1") == 1)
        #expect(service.waitlist.nextFitting(for: "P1", capacity: .compact) == nil)
    }

    @Test func statusWithNoWaitersOmitsTheWaitingSuffix() {
        let board = GarageBoard(occupant: ["P1": Vehicle(plate: "old", size: .standard)], capacity: ["P1": .standard])
        #expect(board.status(for: "P1", waitlist: WaitlistQueue()) == "使用中（old）")
    }

    @Test func garageSummaryOccupiedCountIsUnaffectedByTheFix() {
        let board = GarageBoard(occupant: ["P1": Vehicle(plate: "old", size: .standard)], capacity: ["P1": .standard])
        #expect(GarageSummary.occupiedCount(["P1", "P2"], board: board) == 1)
    }
}
