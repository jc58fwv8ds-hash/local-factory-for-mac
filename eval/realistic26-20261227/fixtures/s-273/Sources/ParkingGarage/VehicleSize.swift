public enum VehicleSize: Sendable, Comparable {
    case compact, standard, oversized

    private var rank: Int {
        switch self {
        case .compact: return 0
        case .standard: return 1
        case .oversized: return 2
        }
    }

    public static func < (lhs: VehicleSize, rhs: VehicleSize) -> Bool { lhs.rank < rhs.rank }
}
