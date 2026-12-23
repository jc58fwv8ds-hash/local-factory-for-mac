import Foundation

/// The measured rules as a Swift file for the app (2026-12-23: told in words, each file of the plan made up its own names and
/// values for them, and nine repairs went over names that were not there). Tried in the iPhone Simulator, iOS 27, 2026-12-24:
/// a text colour on the outermost view also colours the words on a filled button; a list in groups cuts off square corners;
/// `.fontWeight(.regular)` outside also takes the bold out of `.headline` inside; the settings for a list's row do nothing outside
/// a list, so they go with the card (told as a step of their own, they were left out, and white bands stayed behind the cards).
/// Told file by file, the row's own file and the list around it both put the card on: a frame stood in a frame, so the card knows
/// when it is inside one. A screen's title stays 16 points from the edge whatever the rest does, so it is moved in by its text.
extension DesignTaste {
    var lookFile: String {
        let main = block?.face ?? text ?? TasteColor(0, 0, 0), onMain = block?.text ?? ground, ink = text ?? TasteColor(0, 0, 0)
        let isLight = ground.lab.0 >= 50, isBold = letters?.isHeadingBold == true
        var lines = [
            "import SwiftUI", "",
            "/// 参考の画像から測った見た目の規則。画面のファイルは、色・書体・余白・角にここの値だけを使う。",
            "enum Look {",
            color("ground", ground), color("text", ink), color("main", main), color("onMain", onMain),
        ]
        if let accent { lines += [color("accent", accent), color("onAccent", readable(on: accent))] }
        if let frame {
            lines.append(color("face", frame.face))
            if let line = frame.line { lines += [color("line", line), "    static let lineWidth: CGFloat = \(Self.number(frame.lineWidth))"] }
            lines += ["    static let radius: CGFloat = \(Self.number(frame.radius.rounded()))", "    static let inset: CGFloat = \(Self.number(inset))"]
        }
        lines += [
            "    static let margin: CGFloat = \(Self.number(sideMargin))", "",
            font("heading", headingSize, headingStyle, isBold: isBold), font("bodyText", 17, "body", isBold: letters?.isBodyBold == true),
            font("small", 13, "footnote", isBold: letters?.isBodyBold == true), "",
            "    #if os(iOS)",
            "    /// 画面の題名(.navigationTitle)の書体と色。",
            "    @MainActor static let titles: Void = {",
            "        func font(_ size: CGFloat) -> UIFont { UIFontMetrics.default.scaledFont(for: \(titleFont(isBold: isBold))) }",
            sideMargin > 16 ? "        let indent = NSMutableParagraphStyle(); indent.firstLineHeadIndent = Look.margin - 16" : nil,
            "        UINavigationBar.appearance().largeTitleTextAttributes = [.font: font(\(Self.number(headingSize))), .foregroundColor: UIColor(Look.text)\(sideMargin > 16 ? ", .paragraphStyle: indent" : "")]",
            "        UINavigationBar.appearance().titleTextAttributes = [.font: font(17), .foregroundColor: UIColor(Look.text)]",
            "    }()",
            "    #endif",
            "}", "",
            "extension View {",
            "    /// 画面ごとに、NavigationStack のすぐ内側の部品へ付ける: 地の色、書体、文字の色。",
            "    func lookScreen() -> some View {",
            "        #if os(iOS)", "        _ = Look.titles", "        #endif",
            "        return font(Look.bodyText)" + (isBold || letters?.isBodyBold == true ? "" : ".fontWeight(.regular)") + ".foregroundStyle(Look.text).tint(Look.main)",
            "            .listStyle(.plain).scrollContentBackground(.hidden).background(Look.ground).preferredColorScheme(\(isLight ? ".light" : ".dark"))",
            "    }",
        ].compactMap { $0 }
        if frame != nil {
            lines += [
                "", "    /// 内容を囲む枠。List の行では、行の地と区切り線も消す。枠の中でもう一度付けても、枠は一つだけ出る。",
                "    func lookCard() -> some View { modifier(LookCard()) }",
            ]
        }
        lines += [
            "", "    /// 目立つボタン。", "    func lookButton() -> some View {",
            "        buttonStyle(.borderedProminent).buttonBorderShape(\(buttonShape)).tint(Look.main).foregroundStyle(Look.onMain)",
            "    }",
        ]
        if accent != nil {
            lines += [
                "", "    /// 状態を示す小さな文字。", "    func lookTag() -> some View {",
                "        font(Look.small).foregroundStyle(Look.onAccent).padding(.horizontal, 8).padding(.vertical, 3)",
                "            .background(Look.accent, in: RoundedRectangle(cornerRadius: \(Self.number(min(4, frame?.radius ?? 4)))))",
                "    }",
            ]
        }
        return (lines + ["}"] + card).joined(separator: "\n")
    }

    private var card: [String] {
        guard let frame else { return [] }
        let shape = "RoundedRectangle(cornerRadius: Look.radius)"
        return [
            "", "struct LookCard: ViewModifier {", "    @Environment(\\.isInLookCard) private var isInside", "",
            "    func body(content: Content) -> some View {", "        if isInside {", "            content", "        } else {",
            "            content.environment(\\.isInLookCard, true).padding(Look.inset)",
            "                .background(Look.face, in: \(shape))",
            frame.line == nil ? nil : "                .overlay(\(shape).strokeBorder(Look.line, lineWidth: Look.lineWidth))",
            frame.hasShadow ? "                .shadow(color: .black.opacity(0.12), radius: 8, y: 4)" : nil,
            "                .listRowBackground(Color.clear).listRowSeparator(.hidden)",
            "                .listRowInsets(EdgeInsets(top: 6, leading: Look.margin, bottom: 6, trailing: Look.margin))",
            "        }", "    }", "}", "",
            "extension EnvironmentValues {", "    @Entry var isInLookCard = false", "}",
        ].compactMap { $0 }
    }

    /// A button of the usual size is 34 points high.
    private var buttonShape: String {
        let share = block?.radiusShare ?? min(0.5, (frame?.radius ?? 8) / 34)
        return share > 0.4 ? ".capsule" : ".roundedRectangle(radius: \(Self.number(share > 0 ? max(1, (share * 34).rounded()) : 0)))"
    }

    private func color(_ name: String, _ value: TasteColor) -> String {
        func part(_ channel: Int) -> String { String(format: "%.3f", Double(channel) / 255) }
        return "    static let \(name) = Color(red: \(part(value.red)), green: \(part(value.green)), blue: \(part(value.blue))) // \(value.hex)"
    }

    /// `.serif` leaves Japanese letters in ゴシック, so the font is named.
    private func font(_ name: String, _ size: Double, _ style: String, isBold: Bool) -> String {
        letters?.isSerif == true
            ? "    static let \(name) = Font.custom(\"\(Self.serifName(isBold))\", size: \(Self.number(size)), relativeTo: .\(style))"
            : "    static let \(name) = Font.system(.\(style), weight: \(isBold ? ".bold" : ".regular"))"
    }

    /// The text style nearest to the size: 28, 22 and 20 points, which grow with the person's own text size.
    private var headingStyle: String { headingSize >= 25 ? "title" : headingSize >= 21 ? "title2" : "title3" }

    private func titleFont(isBold: Bool) -> String {
        let system = ".systemFont(ofSize: size, weight: \(isBold ? ".bold" : ".regular"))"
        return letters?.isSerif == true ? "UIFont(name: \"\(Self.serifName(isBold))\", size: size) ?? \(system)" : system
    }

    private static func serifName(_ isBold: Bool) -> String { isBold ? "HiraMinProN-W6" : "HiraMinProN-W3" }

    /// The app's own text colour unless it cannot be read there.
    private func readable(on paper: TasteColor) -> TasteColor {
        if let text, abs(text.lab.0 - paper.lab.0) >= 40 { return text }
        return paper.lab.0 >= 50 ? TasteColor(0, 0, 0) : TasteColor(255, 255, 255)
    }
}
