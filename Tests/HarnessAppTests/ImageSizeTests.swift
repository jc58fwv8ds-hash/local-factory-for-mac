import Foundation
import Testing
@testable import HarnessCore

/// 画像サイズの選択（2026-12-24, GUI 差異 F1）: 選んだ値が {width}/{height} に渡す2つの数になる。
struct ImageSizeTests {
    @Test func aChoiceSplitsIntoWidthAndHeight() {
        #expect(ImageSize.dimensions(of: "1024x1536") == (width: "1024", height: "1536"))
        #expect(ImageSize.dimensions(of: "1536x1024") == (width: "1536", height: "1024"))
    }

    @Test func somethingNotOfThatShapeFallsBackToTheDefault() {
        #expect(ImageSize.dimensions(of: "") == (width: "1024", height: "1024"))
        #expect(ImageSize.dimensions(of: "square") == (width: "1024", height: "1024"))
        #expect(ImageSize.dimensions(of: "1024x") == (width: "1024", height: "1024"))
    }

    @Test func theChoicesListedAreAllWidthByHeight() {
        for choice in ImageSize.choices {
            let parts = choice.split(separator: "x")
            #expect(parts.count == 2)
            #expect(ImageSize.dimensions(of: choice) == (width: String(parts[0]), height: String(parts[1])))
        }
    }
}
