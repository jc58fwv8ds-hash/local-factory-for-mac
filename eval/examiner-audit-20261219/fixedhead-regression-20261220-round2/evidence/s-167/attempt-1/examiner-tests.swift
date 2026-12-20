import Foundation
import Testing
@testable import OrderKit

@Test func examiner_orderTotalBasicSum() throws {
    let observed = try (orderTotal(items: [("apple", 100, 3), ("banana", 200, 2)]))
    #expect(observed == 700)
}

@Test func examiner_orderTotalIgnoresZeroQuantity() throws {
    let observed = try (orderTotal(items: [("apple", 100, 0), ("banana", 200, 2)]))
    #expect(observed == 400)
}

@Test func examiner_orderTotalIgnoresNonPositivePrice() throws {
    let observed = try (orderTotal(items: [("apple", 0, 5), ("banana", 200, 2)]))
    #expect(observed == 400)
}

@Test func examiner_orderTotalIgnoresNegativePrice() throws {
    let observed = try (orderTotal(items: [("apple", -10, 3)]))
    #expect(observed == 0)
}

@Test func examiner_orderTotalIgnoresNegativeQuantity() throws {
    let observed = try (orderTotal(items: [("apple", 100, -1)]))
    #expect(observed == 0)
}

@Test func examiner_canFulfillAggregatesDuplicateItems() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_canFulfillEmptyOrderIsTrue() throws {
    let observed = try (canFulfill(order: [], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_canFulfillZeroQuantityRowReturnsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("banana", 0)], stock: ["apple": 5, "banana": 10]))
    #expect(observed == false)
}

@Test func examiner_canFulfillNonEmptyOrderNonEmptyStockResultIsNonNegative() throws {
    for input in [([(name: "apple", quantity: 1)], ["apple": 5]), ([(name: "apple", quantity: 0)], ["apple": 5]), ([(name: "apple", quantity: 100)], ["apple": 100]), ([(name: "apple", quantity: 1)], [:])] {
        do {
            let result = try (canFulfill(order: input.0, stock: input.1))
            #expect(!input.0.isEmpty || result == true, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}


@Test func examiner_orderTotalEmptyItemsReturnsZero() throws {
    let observed = try (orderTotal(items: []))
    #expect(observed == 0)
}

@Test func examiner_canFulfillMissingItemInStockReturnsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 1), ("cherry", 2)], stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_orderTotalAllItemsIgnoredReturnsZero() throws {
    let observed = try (orderTotal(items: [("apple", 0, 3), ("banana", 100, 0), ("cherry", -5, -2)]))
    #expect(observed == 0)
}

@Test func examiner_canFulfillAggregatedDuplicatesTotalEqualsStock() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 2)], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_canFulfillAggregatedDuplicatesTotalExceedsStock() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_canFulfillAggregatedTotalBelowStock() throws {
    let observed = try (canFulfill(order: [("apple", 2), ("apple", 2)], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_canFulfillEmptyOrderReturnsTrue() throws {
    let observed = try (canFulfill(order: [], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_canFulfillEmptyStockReturnsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 1)], stock: [:]))
    #expect(observed == false)
}

@Test func examiner_canFulfillExactlyEnoughStock() throws {
    let observed = try (canFulfill(order: [("apple", 5)], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_canFulfillNegativeQuantityRowReturnsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("banana", -1)], stock: ["apple": 5, "banana": 10]))
    #expect(observed == false)
}


@Test func examiner_canFulfillOneShortReturnsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 6)], stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_orderTotalBasicTwoItems() throws {
    let observed = try (orderTotal(items: [("apple", 100, 3), ("banana", 200, 2)]))
    #expect(observed == 700)
}

@Test func examiner_orderTotalBoundaryPriceOneQuantityOne() throws {
    let observed = try (orderTotal(items: [("apple", 1, 1)]))
    #expect(observed == 1)
}

@Test func examiner_orderTotalMultipleZeroQuantityItemsSkipped() throws {
    let observed = try (orderTotal(items: [("apple", 100, 3), ("banana", 200, 0), ("cherry", 50, 2)]))
    #expect(observed == 400)
}


@Test func examiner_orderTotalZeroPriceIgnoredBoundary() throws {
    let observed = try (orderTotal(items: [("apple", 0, 5), ("banana", 200, 2)]))
    #expect(observed == 400)
}

@Test func examiner_orderTotalZeroQuantityIgnoredBoundary() throws {
    let observed = try (orderTotal(items: [("apple", 100, 0), ("banana", 200, 2)]))
    #expect(observed == 400)
}

@Test func examiner_canFulfillAggregatedDuplicates() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 5]))
    #expect(observed == false)
}


@Test func examiner_canFulfillItemNotInStockIsFalse() throws {
    let observed = try (canFulfill(order: [("apple", 1)], stock: ["banana": 10]))
    #expect(observed == false)
}

@Test func examiner_counterexampleCanFulfillDuplicatesAggregated() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 5]))
    #expect(observed == false)
}

@Test func examiner_counterexampleCanFulfillEmptyOrder() throws {
    let observed = try (canFulfill(order: [], stock: ["apple": 5]))
    #expect(observed == true)
}

@Test func examiner_counterexampleOrderTotalAllValid() throws {
    let observed = try (orderTotal(items: [("apple", 100, 3), ("banana", 200, 2)]))
    #expect(observed == 700)
}

@Test func examiner_orderTotalAllItemsValid() throws {
    let observed = try (orderTotal(items: [("apple", 100, 3), ("banana", 200, 2)]))
    #expect(observed == 700)
}

@Test func examiner_orderTotalEmptyItems() throws {
    let observed = try (orderTotal(items: []))
    #expect(observed == 0)
}


@Test func examiner_orderTotalNegativePriceIgnored() throws {
    let observed = try (orderTotal(items: [("apple", -10, 3)]))
    #expect(observed == 0)
}

@Test func examiner_orderTotalNegativeQuantityIgnored() throws {
    let observed = try (orderTotal(items: [("apple", 100, -1)]))
    #expect(observed == 0)
}

@Test func examiner_orderTotalZeroPriceIgnored() throws {
    let observed = try (orderTotal(items: [("apple", 0, 5), ("banana", 200, 2)]))
    #expect(observed == 400)
}

@Test func examiner_orderTotalZeroQuantityIgnored() throws {
    let observed = try (orderTotal(items: [("apple", 100, 0), ("banana", 200, 2)]))
    #expect(observed == 400)
}
