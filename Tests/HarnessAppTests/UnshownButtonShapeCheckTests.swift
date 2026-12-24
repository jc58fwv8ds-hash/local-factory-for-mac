import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: 「ここのボタンの形を丸から四角にして」, with the button circled in a screenshot, was reported as done; the picture of
/// the finished app was the same to the pixel. Every form here was drawn in the simulator.
@Suite struct UnshownButtonShapeCheckTests {
    /// The row of the plant app as the run left it, with these modifiers on its button.
    private static func row(_ modifiers: String, button: String = "Button(\"水をあげた\") {\n                onWater()\n            }") -> String {
        """
        struct PlantRowView: View {
            let onWater: () -> Void
            var body: some View {
                HStack {
                    \(button)
                    \(modifiers)
                    .accessibilityLabel("水をあげた")
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(.thinMaterial))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
        """
    }

    private func found(_ text: String) -> [UnshownButtonShapeCheck.Finding] { UnshownButtonShapeCheck.findings(in: "Row.swift", text) }

    @Test func theButtonOfThePlantAppIsFound() throws {
        let button = found(Self.row(".buttonStyle(.borderedProminent)\n            .clipShape(RoundedRectangle(cornerRadius: 10))"))
        #expect(button == [.init(path: "Row.swift", line: 9, cut: ".clipShape")])
        #expect(try #require(button.first).message.contains("`.buttonBorderShape(.roundedRectangle(radius: …))`"))
    }

    /// 2026-12-25 mutation audit: `UnevenRoundedRectangle` and `ContainerRelativeShape` had no case of their own in the
    /// original list below; dropping them from the shape pattern passed every test here.
    @Test(arguments: [
        ".buttonStyle(.borderedProminent).clipShape(Rectangle())",
        ".buttonStyle(.borderedProminent).clipShape(.rect(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).cornerRadius(8)",
        ".buttonStyle(.borderedProminent).mask(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).padding(2).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).buttonBorderShape(.automatic).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent)\n.controlSize(.large)\n.tint(.blue)\n.clipShape(\n    RoundedRectangle(cornerRadius: 8)\n)",
        ".clipShape(RoundedRectangle(cornerRadius: 8)).buttonStyle(.borderedProminent)",
        ".buttonStyle(.bordered).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(BorderedProminentButtonStyle()).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.glassProminent).clipShape(Rectangle())",
        ".buttonStyle(.borderedProminent).clipShape(UnevenRoundedRectangle(topLeadingRadius: 8))",
        ".buttonStyle(.borderedProminent).clipShape(ContainerRelativeShape())",
    ])
    func aCutWithoutEffectIsFound(modifiers: String) {
        #expect(found(Self.row(modifiers)).count == 1)
        #expect(found(Self.row(modifiers, button: "Button {\n onWater()\n} label: {\n Text(\"水をあげた\")\n}")).count == 1)
    }

    /// The forms that do show on the iPhone, and those that ask for the capsule.
    @Test(arguments: [
        ".buttonStyle(.borderedProminent)",
        ".buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 8))",
        ".buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).background(.blue).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).frame(width: 70, height: 24).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.plain).padding(8).background(.blue).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".padding(8).background(.blue).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(WaterButtonStyle()).clipShape(RoundedRectangle(cornerRadius: 8))",
        ".buttonStyle(.borderedProminent).clipShape(Capsule())",
        ".buttonStyle(.borderedProminent) // .clipShape(RoundedRectangle(cornerRadius: 8))",
    ])
    func whatShowsIsLeftAlone(modifiers: String) {
        #expect(found(Self.row(modifiers)).isEmpty)
    }

    /// A card is no button, also when a button stands in it.
    @Test func theViewAroundTheButtonIsLeftAlone() {
        #expect(found("VStack { Button(\"追加\") { add() }.buttonStyle(.borderedProminent) }.background(.white).cornerRadius(12)").isEmpty)
    }

    // MARK: - In a run

    private static func edit(_ old: String, _ new: String) -> String { "<<<<<<< いま\n\(old)\n=======\n\(new)\n>>>>>>> 変更後" }
    private static let style = ".buttonStyle(.borderedProminent)"
    private static let cut = ".clipShape(RoundedRectangle(cornerRadius: 10))"
    private static let second = edit("let second = 1", "let second = 2")

    @Test @MainActor func theRunRepairsWhatItWrote() async throws {
        let border = ".buttonBorderShape(.roundedRectangle(radius: 10))"
        let run = try await ScriptedRun(
            first: Self.row(Self.style),
            written: ["First.swift": [Self.edit(Self.style, Self.style + Self.cut), Self.edit(Self.style + Self.cut, Self.style + border)],
                      "Second.swift": [Self.second]],
            checked: ["OK", "OK"], iPhone: true)
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2 && asked.last?.contains("代わりに `.buttonBorderShape(.roundedRectangle(radius: …))`") == true)
        #expect(run.text("First.swift").contains(Self.style + border))
        #expect(run.reports.last?.hasPrefix("できました。") == true)
    }

    @Test @MainActor func aRunThatCannotRepairItNamesIt() async throws {
        let run = try await ScriptedRun(
            first: Self.row(Self.style),
            written: ["First.swift": [Self.edit(Self.style, Self.style + Self.cut), 
                                      Self.edit(Self.style + Self.cut, Self.style + Self.cut.replacingOccurrences(of: "10", with: "8"))],
                      "Second.swift": [Self.second]],
            checked: ["OK", "OK"], iPhone: true)
        #expect(await run.model.instructions(for: "First.swift").count == 2)
        #expect(run.reports.last?.hasPrefix("できました。") == false && run.reports.last?.contains("画面では何も変えません") == true)
    }

    /// The person sees the capsule and did not ask about it.
    @Test @MainActor func aCutThatStoodThereBeforeIsLeftAlone() async throws {
        let run = try await ScriptedRun(
            first: Self.row(Self.style + Self.cut),
            written: ["First.swift": [Self.edit(".accessibilityLabel(\"水をあげた\")", ".accessibilityLabel(\"水やり\")")], "Second.swift": [Self.second]],
            checked: ["OK", "OK"], iPhone: true)
        #expect(await run.model.instructions(for: "First.swift").count == 1)
        #expect(run.text("First.swift").contains(Self.style + Self.cut))
        #expect(run.reports.last?.hasPrefix("できました。") == true)
    }
}
