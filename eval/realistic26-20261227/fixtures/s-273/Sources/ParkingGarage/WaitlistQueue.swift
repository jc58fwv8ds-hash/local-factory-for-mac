/// Vehicles waiting for a spot to free up, per spot id, FIFO. A vehicle fits a
/// spot only if the vehicle's size is no larger than the spot's capacity
/// (`VehicleSize` is ordered: compact < standard < oversized).
public struct WaitlistQueue: Sendable {
    private var waiting: [String: [Vehicle]] = [:]

    public init() {}

    public mutating func waitFor(spotID: String, vehicle: Vehicle) {
        waiting[spotID, default: []].append(vehicle)
    }

    public func waitCount(for spotID: String) -> Int {
        waiting[spotID]?.count ?? 0
    }

    /// The first vehicle in line that fits within `capacity`, skipping over
    /// anyone too large (they stay in line, still waiting, for a bigger spot).
    public func nextFitting(for spotID: String, capacity: VehicleSize) -> Vehicle? {
        waiting[spotID]?.first { $0.size <= capacity }
    }

    @discardableResult
    public mutating func popFitting(for spotID: String, capacity: VehicleSize) -> Vehicle? {
        guard var list = waiting[spotID], let index = list.firstIndex(where: { $0.size <= capacity }) else {
            return nil
        }
        let found = list.remove(at: index)
        waiting[spotID] = list
        return found
    }
}
