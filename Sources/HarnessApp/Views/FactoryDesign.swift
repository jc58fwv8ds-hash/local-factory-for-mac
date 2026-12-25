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

    /// Pip-Boy phosphor green (CRT input field, supervisor 2026-12-26): the glow colour, not the text colour —
    /// the field keeps black-on-near-white for readability, this is the tube's light around it.
    static let phosphor = Color(red: 0x3a / 255, green: 0xf2 / 255, blue: 0x7a / 255)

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

    /// A faint edge vignette over the whole input screen, behind the field's own `pipBoyGlass` (below). Kept very
    /// light since the field carries the CRT read now; this just darkens the room around the tube.
    func crtOverlay() -> some View {
        overlay {
            RadialGradient(colors: [.clear, .black.opacity(0.14)], center: .center,
                           startRadius: 260, endRadius: 820)
                .allowsHitTesting(false)
        }
    }

    /// The Pip-Boy tube itself (supervisor, 2026-12-26: ガラスの透明感・走査線・蛍光体の発光・湾曲と周辺減光).
    /// Layered back-to-front: a phosphor-tinted glass fill, a curved vignette (the tube's own barrel + edge
    /// falloff, independent of `crtOverlay`'s room vignette), scanlines, a glass glare swoosh, and a green
    /// phosphor glow on the bezel. Text stays black-on-near-white; every layer here sits either behind it
    /// (fill, vignette) or is too faint/thin to reduce contrast (scanlines, glare, bezel).
    func pipBoyGlass(cornerRadius: CGFloat = 7) -> some View {
        background {
            PipBoyGlassBackground(cornerRadius: cornerRadius)
        }
        .overlay {
            PipBoyGlassForeground(cornerRadius: cornerRadius).allowsHitTesting(false)
        }
    }
}

private struct PipBoyGlassBackground: View {
    let cornerRadius: CGFloat

    var body: some View {
        GeometryReader { geo in
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            ZStack {
                shape.fill(
                    LinearGradient(colors: [Color(red: 0.93, green: 1.0, blue: 0.95), Color(red: 0.84, green: 0.95, blue: 0.87)],
                                   startPoint: .top, endPoint: .bottom)
                )
                // 湾曲(barrel): the tube's own corner falloff, tighter and darker than the room vignette.
                shape.fill(
                    RadialGradient(colors: [.clear, FactoryDesign.phosphor.opacity(0.10), .black.opacity(0.22)],
                                   center: .center, startRadius: min(geo.size.width, geo.size.height) * 0.18,
                                   endRadius: max(geo.size.width, geo.size.height) * 0.62)
                )
            }
        }
    }
}

private struct PipBoyGlassForeground: View {
    let cornerRadius: CGFloat

    var body: some View {
        GeometryReader { geo in
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            ZStack {
                scanlines(geo.size)
                // ガラスの透明感: a thin glossy highlight along the top edge only, as light off curved glass —
                // kept clear of the text row (supervisor, 2026-12-26: プレースホルダーが読みづらい).
                shape.fill(
                    LinearGradient(colors: [.white.opacity(0.30), .clear], startPoint: .top, endPoint: .bottom)
                )
                .mask(alignment: .top) { Rectangle().frame(height: geo.size.height * 0.22) }
                // 蛍光体の発光: a thin bright phosphor edge just inside the bezel.
                shape.strokeBorder(FactoryDesign.phosphor.opacity(0.55), lineWidth: 1.25)
                    .blur(radius: 0.6)
                // the bezel itself (screen frame).
                shape.strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5)
            }
            .shadow(color: FactoryDesign.phosphor.opacity(0.45), radius: 9)
            .shadow(color: FactoryDesign.phosphor.opacity(0.25), radius: 18)
        }
    }

    private func scanlines(_ size: CGSize) -> some View {
        Canvas { context, canvasSize in
            var y: CGFloat = 0
            while y < canvasSize.height {
                context.fill(Path(CGRect(x: 0, y: y, width: canvasSize.width, height: 1)), with: .color(.black.opacity(0.11)))
                y += 2.5
            }
        }
        .blendMode(.multiply)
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
