import Testing
@testable import ParkingGarage

struct AcceptanceTests {
    @Test func vacatingASpotWithAFittingWaiterAssignsThatVehicle() {
        var service = GarageService(
            board: GarageBoard(
                occupant: ["P1": Vehicle(plate: "old", size: .standard)],
                capacity: ["P1": .standard]),
            waitlist: WaitlistQueue())
        service.requestSpot(spotID: "P1", vehicle: Vehicle(plate: "new", size: .compact))
        service.vacate(spotID: "P1")
        #expect(service.board.occupant(of: "P1")?.plate == "new")
    }

    @Test func vacatingASpotWithNoWaiterGoesBackToOpen() {
        var service = GarageService(
            board: GarageBoard(
                occupant: ["P1": Vehicle(plate: "old", size: .standard)],
                capacity: ["P1": .standard]),
            waitlist: WaitlistQueue())
        service.vacate(spotID: "P1")
        #expect(service.board.occupant(of: "P1") == nil)
    }

    @Test func statusShowsWaitlistCountWhenSomeoneIsWaiting() {
        var service = GarageService(
            board: GarageBoard(
                occupant: ["P1": Vehicle(plate: "old", size: .standard)],
                capacity: ["P1": .standard]),
            waitlist: WaitlistQueue())
        service.requestSpot(spotID: "P1", vehicle: Vehicle(plate: "new", size: .compact))
        #expect(service.board.status(for: "P1", waitlist: service.waitlist) == "使用中（old）・1台待ち")
    }
}
