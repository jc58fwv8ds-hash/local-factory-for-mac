import SwiftUI

/// Mock v2 palette, read exactly from the HTML concept:
/// body radial #2c538c -> #0a1220 -> #000 with a purple glow,
/// app #050505, stage glass rgba(215,225,240,.17) -> rgba(150,160,185,.07),
/// hairlines #1c1c1c/#262626, text #e5e5e5, dim #8a8a8a, muted #6f6f6f,
/// live accent #57a8ff only for the thing in production.
enum FactoryDesign {
    static let black = Color(red: 0.02, green: 0.02, blue: 0.02) // #050505
    static let stage = Color(red: 0.04, green: 0.07, blue: 0.13) // #0a1220
    static let panel = Color(white: 0.035)
    static let hairline = Color(red: 0.11, green: 0.11, blue: 0.11) // #1c1c1c
    static let hairlineStrong = Color(red: 0.15, green: 0.15, blue: 0.15) // #262626
    static let faint = Color(red: 0.09, green: 0.09, blue: 0.09) // #161616
    static let text = Color(red: 0.90, green: 0.90, blue: 0.90) // #e5e5e5
    static let title = Color(red: 0.95, green: 0.95, blue: 0.95) // #f2f2f2
    static let dim = Color(red: 0.54, green: 0.54, blue: 0.54) // #8a8a8a
    static let muted = Color(red: 0.44, green: 0.44, blue: 0.44) // #6f6f6f
    static let live = Color(red: 0.34, green: 0.66, blue: 1.0) // #57a8ff
}

/// The mock's stage: blue radial glow behind a pale glass sheet.
/// Flat pure black was the colour mismatch — the mock is blue-tinted.
struct FactoryStageBackground: View {
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(
                stops: [
                    .init(color: Color(red: 0.17, green: 0.33, blue: 0.55), location: 0), // #2c538c
                    .init(color: Color(red: 0.04, green: 0.07, blue: 0.13), location: 0.52), // #0a1220
                    .init(color: .black, location: 1)
                ],
                center: UnitPoint(x: 0.66, y: 0.14),
                startRadius: 0, endRadius: 900)
            RadialGradient(
                stops: [
                    .init(color: Color(red: 0.44, green: 0.28, blue: 0.71).opacity(0.20), location: 0),
                    .init(color: .clear, location: 1)
                ],
                center: UnitPoint(x: 0.88, y: 0.88),
                startRadius: 0, endRadius: 700)
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.84, green: 0.88, blue: 0.94).opacity(0.17), location: 0),
                    .init(color: Color(red: 0.69, green: 0.73, blue: 0.80).opacity(0.09), location: 0.55),
                    .init(color: Color(red: 0.59, green: 0.63, blue: 0.73).opacity(0.07), location: 1)
                ],
                startPoint: UnitPoint(x: 0.1, y: 0), endPoint: UnitPoint(x: 0.9, y: 1))
        }
        .ignoresSafeArea()
    }
}
