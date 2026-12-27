public enum ShipmentService {
    // BUG: never consults RouteValidator at all -- always accepts at the plain base rate.
    public static func ship(item: Item, carrier: Carrier) -> ShipmentResult {
        .accepted(totalCents: RateCalculator.baseRate(for: item))
    }
}
