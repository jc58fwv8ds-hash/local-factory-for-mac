import AppKit
import SwiftUI

enum HarnessTextStyle {
    case title
    case title2
    case title3
    case headline
    case body
    case subheadline
    case caption
    case caption2
    case entry // mock thread body: 14

    var size: CGFloat {
        switch self {
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 13
        case .subheadline: 12
        case .caption: 11
        case .caption2: 10
        case .entry: 14
        }
    }

    var defaultWeight: HarnessFontWeight {
        switch self {
        case .headline: .semibold
        case .entry: .reading
        default: .regular
        }
    }
}

/// Mock v2 weights: 300 for the interface, 400 for the text one reads, 200 for the screen titles.
enum HarnessFontWeight {
    case thin
    case light
    case regular
    case reading
    case medium
    case semibold
    case bold

    var helveticaName: String {
        switch self {
        case .thin: "HelveticaNeue-Thin"
        case .light, .regular: "HelveticaNeue-Light"
        case .reading, .medium: "HelveticaNeue"
        case .semibold, .bold: "HelveticaNeue-Medium"
        }
    }

    var hiraginoName: String {
        switch self {
        case .thin: "HiraginoSans-W2"
        case .light, .regular: "HiraginoSans-W3"
        case .reading, .medium: "HiraginoSans-W4"
        case .semibold, .bold: "HiraginoSans-W5"
        }
    }

    /// Only if Helvetica Neue is missing.
    var systemWeight: NSFont.Weight {
        switch self {
        case .thin: .thin
        case .light, .regular: .light
        case .reading, .medium: .regular
        case .semibold, .bold: .medium
        }
    }
}

enum HarnessTypography {
    static func font(
        _ style: HarnessTextStyle,
        weight: HarnessFontWeight? = nil
    ) -> Font {
        font(size: style.size, weight: weight ?? style.defaultWeight)
    }

    static func font(
        size: CGFloat,
        weight: HarnessFontWeight = .regular
    ) -> Font {
        Font(resolvedFont(size: size, weight: weight))
    }

    static func resolvedFont(
        size: CGFloat,
        weight: HarnessFontWeight
    ) -> NSFont {
        let latin = NSFont(name: weight.helveticaName, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: weight.systemWeight)
        let japaneseDescriptor = NSFontDescriptor(
            name: weight.hiraginoName,
            size: size
        )
        let cascadedDescriptor = latin.fontDescriptor.addingAttributes([
            .cascadeList: [japaneseDescriptor]
        ])
        return NSFont(descriptor: cascadedDescriptor, size: size) ?? latin
    }
}

extension Font {
    static func harness(
        _ style: HarnessTextStyle,
        weight: HarnessFontWeight? = nil
    ) -> Font {
        HarnessTypography.font(style, weight: weight)
    }

    static func harness(
        size: CGFloat,
        weight: HarnessFontWeight = .regular
    ) -> Font {
        HarnessTypography.font(size: size, weight: weight)
    }
}
