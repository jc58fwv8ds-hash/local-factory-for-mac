import Foundation
import Testing
@testable import OrderKit

@Test func examiner_OrderSkipsNonPositivePriceAndQuantity() throws {
    let items: [(name: String, price: Int, quantity: Int)] = [("apple", 100, 2), ("banana", 0, 3), ("cherry", 50, 0), ("durian", -10, 5)]
    let observed = try (orderTotal(items: items))
    #expect(observed == 200)
}


@Test func examiner_OrderBoundaryPriceAndQuantity() throws {
    let items: [(name: String, price: Int, quantity: Int)] = [("a", 1, 1), ("b", 0, 1), ("c", 1, 1), ("d", 1, 0), ("e", -1, 1), ("f", -1, 0), ("g", 1, -1)]
    let observed = try (orderTotal(items: items))
    #expect(observed == 2)
}








@Test func examiner_canFulfillAggregatedExactlyMeetsAndExceeds() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 6]))
    #expect(observed == true)
}


@Test func examiner_canFulfillStockBoundary() throws {
    let observed = try (canFulfill(order: [("apple", 3)], stock: ["banana": 10]))
    #expect(observed == false)
}

@Test func examiner_counterexampleCanFulfillAggregatesSameName() throws {
    let order = [("apple", 3), ("apple", 3)]
    let observed = try (canFulfill(order: order, stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_counterexampleCanFulfillZeroQuantityLineIsInvalid() throws {
    let order = [("apple", 3), ("banana", 0)]
    let observed = try (canFulfill(order: order, stock: ["apple": 5, "banana": 10]))
    #expect(observed == false)
}

@Test func examiner_counterexampleOrderTotalPriceBoundary() throws {
    let items = [("x", -10, 5), ("y", 100, 2)]
    let observed = try (orderTotal(items: items))
    #expect(observed == 200)
}

@Test func examiner_orderTotalEmptyAndSingleItem() throws {
    let observed = try (orderTotal(items: [("apple", 100, 1)]))
    #expect(observed == 100)
}

@Test func examiner_orderTotalExampleFromRequest() throws {
    let items = [("apple", 100, 2), ("banana", 50, 3)]
    let observed = try (orderTotal(items: items))
    #expect(observed == 350)
}

