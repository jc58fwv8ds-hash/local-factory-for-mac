import SwiftUI

/// Mock v2 grammar: pure black, hairlines, square corners, light type,
/// colour only for the thing in production.
enum FactoryDesign {
    static let black = Color.black
    static let stage = Color(red: 0.02, green: 0.02, blue: 0.02)
    static let panel = Color(white: 0.035)
    static let hairline = Color(white: 0.14)
    static let faint = Color(white: 0.08)
    static let text = Color(white: 0.90)
    static let dim = Color(white: 0.62)
    static let muted = Color(white: 0.45)
    static let live = Color(red: 0.34, green: 0.66, blue: 1.0) // #57a8ff
}
