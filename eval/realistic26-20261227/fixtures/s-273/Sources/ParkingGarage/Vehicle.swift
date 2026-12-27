public struct Vehicle: Sendable, Hashable {
    public let plate: String
    public let size: VehicleSize
    public init(plate: String, size: VehicleSize) {
        self.plate = plate
        self.size = size
    }
}
