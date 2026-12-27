public struct GarageBoard: Sendable {
    private var occupant: [String: Vehicle]
    private let capacity: [String: VehicleSize]
    public init(occupant: [String: Vehicle] = [:], capacity: [String: VehicleSize]) {
        self.occupant = occupant
        self.capacity = capacity
    }

    public func occupant(of spotID: String) -> Vehicle? { occupant[spotID] }
    public func capacity(of spotID: String) -> VehicleSize? { capacity[spotID] }
    public mutating func assign(spotID: String, to vehicle: Vehicle) { occupant[spotID] = vehicle }
    public mutating func clear(spotID: String) { occupant.removeValue(forKey: spotID) }

    // BUG: never mentions how many vehicles are waiting for this spot.
    public func status(for spotID: String, waitlist: WaitlistQueue) -> String {
        if let vehicle = occupant[spotID] { return "使用中（\(vehicle.plate)）" }
        return "空き"
    }
}
