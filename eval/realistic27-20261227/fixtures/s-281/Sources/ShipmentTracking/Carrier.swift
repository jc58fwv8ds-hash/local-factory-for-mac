public struct Carrier: Sendable {
    public let id: String
    public let offersInsurance: Bool
    public init(id: String, offersInsurance: Bool) {
        self.id = id
        self.offersInsurance = offersInsurance
    }
}
