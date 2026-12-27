import Testing
@testable import ShipmentTracking

struct AcceptanceTests {
    @Test func aFragileItemCostsMoreThanTheSameNonFragileItem() {
        let fragile = Item(id: "I1", isFragile: true)
        let normal = Item(id: "I2", isFragile: false)
        #expect(RateCalculator.baseRate(for: fragile) > RateCalculator.baseRate(for: normal))
    }

    @Test func shippingAFragileItemWithACarrierThatHasNoInsuranceIsRejected() {
        let fragile = Item(id: "I1", isFragile: true)
        let carrier = Carrier(id: "C1", offersInsurance: false)
        #expect(ShipmentService.ship(item: fragile, carrier: carrier) == .rejected(reason: "保険未対応の配送業者です"))
    }

    @Test func shippingANonFragileItemIsAlwaysAccepted() {
        let normal = Item(id: "I2", isFragile: false)
        let carrier = Carrier(id: "C1", offersInsurance: false)
        if case .accepted = ShipmentService.ship(item: normal, carrier: carrier) {} else {
            Issue.record("non-fragile item should be accepted regardless of insurance")
        }
    }
}
