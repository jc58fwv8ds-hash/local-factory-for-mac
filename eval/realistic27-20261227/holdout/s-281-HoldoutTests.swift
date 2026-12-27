import Testing
@testable import ShipmentTracking

struct HoldoutTests {
    @Test func aFragileItemWithAnInsuranceOfferingCarrierIsAcceptedAtTheSurchargedRate() {
        let fragile = Item(id: "I1", isFragile: true)
        let carrier = Carrier(id: "C1", offersInsurance: true)
        #expect(ShipmentService.ship(item: fragile, carrier: carrier)
            == .accepted(totalCents: RateCalculator.baseRate(for: fragile)))
    }

    @Test func requiresInsuranceIsTrueOnlyForFragileItems() {
        #expect(RateCalculator.requiresInsurance(for: Item(id: "I1", isFragile: true)) == true)
        #expect(RateCalculator.requiresInsurance(for: Item(id: "I2", isFragile: false)) == false)
    }

    @Test func routeValidatorRejectsFragileItemsOnNonInsuringCarriersDirectly() {
        let fragile = Item(id: "I1", isFragile: true)
        let carrier = Carrier(id: "C1", offersInsurance: false)
        #expect(RouteValidator.validate(item: fragile, carrier: carrier) == .rejected(reason: "保険未対応の配送業者です"))
    }

    @Test func shipmentSummaryAcceptedCountReflectsRejectionsCorrectly() {
        let fragile = Item(id: "I1", isFragile: true)
        let normal = Item(id: "I2", isFragile: false)
        let noInsurance = Carrier(id: "C1", offersInsurance: false)
        let results = [
            ShipmentService.ship(item: fragile, carrier: noInsurance),
            ShipmentService.ship(item: normal, carrier: noInsurance),
        ]
        #expect(ShipmentSummary.acceptedCount(results) == 1)
    }
}
