import Foundation
import Testing
@testable import UnitConverter24

struct AcceptanceTests {
    @Test func validConversionSucceedsAndRecordsHistory() {
        UserDefaults.standard.removeObject(forKey: "converter.history")
        let store = UnitConverterStore()
        let result = store.convert(input: "10", kilometersToMiles: true)
        switch result {
        case .success(let value): #expect(abs(value - 6.21371) < 0.0001)
        case .failure: Issue.record("expected success")
        }
        let history = UnitConverterStore().history
        #expect(history.count == 1)
        #expect(history[0].input == 10)
        #expect(history[0].kilometersToMiles == true)
    }

    @Test func nonNumericInputFailsAsNotANumberAndDoesNotRecordHistory() {
        UserDefaults.standard.removeObject(forKey: "converter.history")
        let store = UnitConverterStore()
        let result = store.convert(input: "abc", kilometersToMiles: true)
        #expect(result == .failure(.notANumber))
        #expect(UnitConverterStore().history.isEmpty)
    }

    @Test func negativeInputFailsAsNegativeValueNotAllowedAndDoesNotRecordHistory() {
        UserDefaults.standard.removeObject(forKey: "converter.history")
        let store = UnitConverterStore()
        let result = store.convert(input: "-5", kilometersToMiles: true)
        #expect(result == .failure(.negativeValueNotAllowed))
        #expect(UnitConverterStore().history.isEmpty)
    }

    @Test func theTwoErrorCasesAreDistinct() {
        #expect(UnitConverterStore.ConversionError.notANumber != .negativeValueNotAllowed)
    }

    @Test func multipleConversionsKeepOrderAndSurviveANewInstance() {
        UserDefaults.standard.removeObject(forKey: "converter.history")
        let store = UnitConverterStore()
        _ = store.convert(input: "1", kilometersToMiles: true)
        _ = store.convert(input: "1", kilometersToMiles: false)
        let history = UnitConverterStore().history
        #expect(history.count == 2)
        #expect(history[0].kilometersToMiles == true)
        #expect(history[1].kilometersToMiles == false)
    }

    @Test func corruptedStoredDataDoesNotCrashAndLoadsAsEmpty() {
        UserDefaults.standard.set(Data([0xFF, 0x00, 0x13, 0x37]), forKey: "converter.history")
        #expect(UnitConverterStore().history.isEmpty)
    }
}
