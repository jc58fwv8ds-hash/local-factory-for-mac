import SwiftUI

/// Mock v2 palette, value for value from the HTML concept (2026-12-09): the window is #050505, the work area a grey
/// glass sheet over it (`FactoryStage`), and the only colour is the blue of what is in production.
enum FactoryDesign {
    static let black = grey(0x05)
    static let hairline = grey(0x1c)
    static let searchLine = Color(red: 0x2b / 255, green: 0x2b / 255, blue: 0x33 / 255)
    static let boxLine = Color(red: 0x7a / 255, green: 0x7a / 255, blue: 0x82 / 255)
    static let buttonLine = grey(0x4a)
    static let lightLine = grey(0x3a)
    static let glassLine = Color.white.opacity(0.08)
    static let glassLineMedium = Color.white.opacity(0.10)
    static let tileLine = Color.white.opacity(0.14)
    static let glassLineStrong = Color.white.opacity(0.16)
    static let selectionLine = Color.white.opacity(0.28)
    static let emptyTile = Color.white.opacity(0.03)

    static let title = grey(0xf2)
    static let okText = grey(0xf0)
    static let bodyText = grey(0xe9)
    static let text = grey(0xe5)
    static let action = grey(0xd8)
    static let rowText = grey(0xd5)
    static let brand = grey(0xcf)
    static let link = grey(0xbd)
    static let bodyDim = grey(0xbc)
    static let loopText = grey(0xb5)
    static let sub = grey(0xa8)
    static let caption = grey(0x9a)
    static let menu = grey(0x8f)
    static let dim = grey(0x8a)
    static let quiet = grey(0x77)
    static let muted = grey(0x6f)
    static let arrow = grey(0x55)

    static let live = Color(red: 0x57 / 255, green: 0xa8 / 255, blue: 1)
    static let liveOnWhite = Color(red: 0x0b / 255, green: 0x62 / 255, blue: 0xd6 / 255)
    static let failed = Color(red: 0xd9 / 255, green: 0x8c / 255, blue: 0x7a / 255)

    private static func grey(_ value: Int) -> Color {
        Color(red: Double(value) / 255, green: Double(value) / 255, blue: Double(value) / 255)
    }
}

extension View {
    /// The glow of the blue text on the glass (`text-shadow: 0 0 14px`).
    func liveGlow(_ isOn: Bool = true) -> some View {
        shadow(color: isOn ? Color(red: 110 / 255, green: 180 / 255, blue: 1).opacity(0.9) : .clear, radius: isOn ? 7 : 0)
    }

    /// Small capitals of the labels above titles and entries.
    func factoryLabel(tracking: CGFloat = 3.7) -> some View {
        font(.harness(size: 11)).tracking(tracking).foregroundStyle(FactoryDesign.dim)
    }

    func factoryLine(_ edge: Alignment, _ color: Color = FactoryDesign.glassLine) -> some View {
        overlay(alignment: edge) { Rectangle().fill(color).frame(height: 1) }
    }

    /// Scan lines, a faint bloom on them, and edge vignette over the input screen (supervisor, 2026-12-25:
    /// 白地の入力欄に対するCRT感。文字の可読性を落とさないよう、不透明度はごく低く抑える). Hit-testing passes
    /// through, so it never blocks typing or taps.
    func crtOverlay() -> some View {
        overlay { CRTOverlayView().allowsHitTesting(false) }
    }
}

private struct CRTOverlayView: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                scanlines(geo.size)
                scanlines(geo.size).blur(radius: 1.4).opacity(0.6)   // わずかなにじみ
                RadialGradient(
                    colors: [.clear, .black.opacity(0.16)],
                    center: .center,
                    startRadius: min(geo.size.width, geo.size.height) * 0.22,
                    endRadius: max(geo.size.width, geo.size.height) * 0.74
                )
            }
        }
    }

    private func scanlines(_ size: CGSize) -> some View {
        Canvas { context, canvasSize in
            var y: CGFloat = 0
            while y < canvasSize.height {
                context.fill(Path(CGRect(x: 0, y: y, width: canvasSize.width, height: 1)), with: .color(.black.opacity(0.05)))
                y += 3
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Every screen's head: label, 33pt title, one line below it with room for controls at its right end.
struct FactoryHead<Trailing: View>: View {
    let eyebrow: String
    let title: String
    let sub: Text?
    let trailing: Trailing

    init(eyebrow: String, title: String, sub: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.eyebrow = eyebrow
        self.title = title
        self.sub = sub
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow.uppercased()).factoryLabel(tracking: 3.1).lineLimit(1)
            Text(title)
                .font(.harness(size: 33, weight: .thin)).tracking(2)
                .foregroundStyle(FactoryDesign.title).lineLimit(1)
                .padding(.top, 10)
            HStack(spacing: 18) {
                (sub ?? Text(verbatim: " "))
                    .font(.harness(size: 12.5)).tracking(0.5)
                    .foregroundStyle(FactoryDesign.sub).lineLimit(1)
                Spacer(minLength: 0)
                trailing.padding(.vertical, -10)   // a box may stand taller than the line, as in the mock
            }
            .padding(.top, 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension FactoryHead where Trailing == EmptyView {
    init(eyebrow: String, title: String, sub: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, sub: sub.map { Text($0) }) { EmptyView() }
    }
}

/// A screen of the work area that scrolls as a whole: 30pt margins, head first.
struct FactoryScreen<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(30)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A block of the conversation or of a settings-like screen: label, content, a thin line below.
struct FactoryEntry<Content: View>: View {
    let label: String
    var isLast = false
    var note: String?
    var spacing: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(label.uppercased()).factoryLabel()
                Spacer(minLength: 0)
                if let note {
                    Text(note).font(.harness(size: 11)).tracking(1.1).foregroundStyle(FactoryDesign.muted)
                }
            }
            .padding(.bottom, 10)
            VStack(alignment: .leading, spacing: spacing) { content }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryLine(.bottom, isLast ? .clear : FactoryDesign.glassLine)
    }
}

extension Text {
    /// The text one reads: 14pt, 400, lines 28pt apart.
    func factoryBody(dim: Bool = false) -> some View {
        font(.harness(.entry)).lineSpacing(FactoryText.entryLineSpacing)
            .foregroundStyle(dim ? FactoryDesign.bodyDim : FactoryDesign.bodyText)
            .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, FactoryText.entryLineSpacing / 2)
    }

    func factoryCaption() -> some View {
        font(.harness(size: 11)).tracking(0.7).foregroundStyle(FactoryDesign.caption)
    }
}

enum FactoryText {
    static let entryLineSpacing: CGFloat = 11.5
    static let entryWidth: CGFloat = 640
}
