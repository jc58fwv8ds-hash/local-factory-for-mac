import SwiftUI

/// The controls of the mock: text links (underlined under the pointer, one shake when pressed), the black 「作る →」
/// button and the outlined box. There is no other button shape in the window.
struct FactoryLinkStyle: ButtonStyle {
    var color = FactoryDesign.link
    var tracking: CGFloat = 2.4

    func makeBody(configuration: Configuration) -> some View {
        FactoryLinkBody(configuration: configuration, color: color, tracking: tracking)
    }
}

private struct FactoryLinkBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyle.Configuration
    let color: Color
    let tracking: CGFloat
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.harness(size: 11)).tracking(tracking).lineLimit(1)
            .foregroundStyle(isEnabled ? color : FactoryDesign.muted.opacity(0.7))
            .overlay(alignment: .bottom) {
                if isHovering && isEnabled { Rectangle().fill(color).frame(height: 1).offset(y: 4) }
            }
            .padding(.vertical, 6).padding(.horizontal, 2)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .burst(on: configuration.isPressed)
    }
}

/// 「作る →」: black, #4a4a4a line.
struct FactoryMainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FactoryBoxBody(configuration: configuration, line: FactoryDesign.buttonLine, fill: .black,
                       color: FactoryDesign.text, tracking: 3.3, insets: .init(top: 11, leading: 22, bottom: 11, trailing: 19))
    }
}

/// PREVIEW, 承認する: a thin box without a ground.
struct FactoryBoxButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FactoryBoxBody(configuration: configuration, line: FactoryDesign.boxLine, fill: .clear,
                       color: .white, tracking: 2.4, insets: .init(top: 7, leading: 16, bottom: 7, trailing: 14))
    }
}

private struct FactoryBoxBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyle.Configuration
    let line: Color
    let fill: Color
    let color: Color
    let tracking: CGFloat
    let insets: EdgeInsets
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.harness(size: 11)).tracking(tracking).lineLimit(1).fixedSize()
            .foregroundStyle(isEnabled ? color : FactoryDesign.muted)
            .padding(insets)
            .background(fill)
            .overlay { Rectangle().strokeBorder(isHovering && isEnabled ? Color.white : line, lineWidth: 1) }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .burst(on: configuration.isPressed)
    }
}

extension ButtonStyle where Self == FactoryLinkStyle {
    static var factoryLink: FactoryLinkStyle { FactoryLinkStyle() }
    static func factoryLink(_ color: Color, tracking: CGFloat = 2.4) -> FactoryLinkStyle {
        FactoryLinkStyle(color: color, tracking: tracking)
    }
}

/// One of a row of kinds (`.modes span`): white with a blue line below when it is the current one.
struct FactoryModeStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View { FactoryModeBody(configuration: configuration, isSelected: isSelected) }
}

private struct FactoryModeBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.harness(size: 10.5)).tracking(3.1).lineLimit(1).fixedSize()
            .foregroundStyle(isSelected ? Color.white : !isEnabled ? FactoryDesign.arrow : isHovering ? FactoryDesign.link : FactoryDesign.muted)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) { if isSelected { Rectangle().fill(FactoryDesign.live).frame(height: 1) } }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .burst(on: configuration.isPressed)
    }
}

extension ButtonStyle where Self == FactoryModeStyle {
    static func factoryMode(isSelected: Bool) -> FactoryModeStyle { FactoryModeStyle(isSelected: isSelected) }
}

extension ButtonStyle where Self == FactoryMainButtonStyle {
    static var factoryMain: FactoryMainButtonStyle { FactoryMainButtonStyle() }
}

extension ButtonStyle where Self == FactoryBoxButtonStyle {
    static var factoryBox: FactoryBoxButtonStyle { FactoryBoxButtonStyle() }
}

/// A text-only link (11pt, no chrome).
struct FactoryTextLink: View {
    let title: String
    var isDim = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.factoryLink(isDim ? FactoryDesign.quiet : FactoryDesign.link))
    }
}

/// One line of writing without a frame; its prompt has the mock's grey, not the system's.
struct FactoryField: View {
    let prompt: String
    @Binding var text: String
    var size: CGFloat = 13.5
    var tracking: CGFloat = 0.55
    var promptColor = FactoryDesign.dim
    /// nil keeps the prompt at `size` (every screen but the CRT field, unchanged). The CRT field passes a
    /// larger value: the supervisor found the placeholder too small to read against the tube's glass (2026-12-26).
    var promptSize: CGFloat?
    var lineLimit: ClosedRange<Int> = 1...1
    /// White-on-black screens pass nothing (unchanged). The CRT input field passes white/black so the
    /// typed text stays readable against the bright background the supervisor asked for (2026-12-25).
    var textColor = FactoryDesign.text
    /// The Pip-Boy tube treatment (supervisor, 2026-12-26: ガラスの透明感・走査線・蛍光体の発光・湾曲と周辺減光).
    /// See `pipBoyGlass()` in FactoryDesign.swift.
    var pipBoyScreen = false
    var tint: Color = .white

    var body: some View {
        ZStack(alignment: .leading) {
            // AppKit's own placeholder vibrancy ignores an explicit colour on a bright/CRT field (confirmed on
            // screen, 2026-12-26: the native `prompt:` text stayed pale on the green glass regardless of the
            // colour passed to it) — so the Pip-Boy field draws its own placeholder instead, fully under our
            // control, and gives the native one an empty string so it never shows.
            if pipBoyScreen, text.isEmpty {
                Text(prompt).font(.harness(size: promptSize ?? size)).tracking(tracking).foregroundStyle(promptColor)
                    .allowsHitTesting(false)
            }
            TextField("", text: $text, prompt: pipBoyScreen ? nil : Text(prompt).font(.harness(size: promptSize ?? size)).foregroundStyle(promptColor),
                       axis: lineLimit.upperBound > 1 ? .vertical : .horizontal)
                .textFieldStyle(.plain)
                .lineLimit(lineLimit)
                .font(.harness(size: size)).tracking(tracking)
                .foregroundStyle(textColor)
                .tint(tint)
                .accessibilityLabel(prompt)
        }
        .padding(pipBoyScreen ? 10 : 0)
        .modifier(PipBoyFieldModifier(isOn: pipBoyScreen))
    }
}

private struct PipBoyFieldModifier: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View {
        if isOn { content.pipBoyGlass() } else { content }
    }
}

/// A choice shown as its value alone (`.opt`); pressing it opens the list.
struct FactoryChoice<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, name: String)]
    @Binding var selection: Value
    var color = FactoryDesign.link

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Text(options.first { $0.value == selection }?.name ?? label)
        }
        .menuStyle(.button).buttonStyle(.factoryLink(color, tracking: 2)).menuIndicator(.hidden)
        .fixedSize()
        .help(label).accessibilityLabel(label)
    }
}

/// The bar at the top of a screen that makes something: one line to write in, the settings, one button.
struct FactoryGenerationBar<Options: View>: View {
    let prompt: String
    @Binding var text: String
    let button: String
    var isEnabled = true
    let submit: () -> Void
    @ViewBuilder let options: Options
    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(spacing: 16) {
            FactoryField(prompt: prompt, text: $text, lineLimit: 1...6)
                .focused($isWriting)
                .onSubmit { if isEnabled { send() } }
            options
            Button(button, action: send).buttonStyle(.factoryMain).disabled(!isEnabled)
        }
        .padding(.vertical, 14)
        .factoryLine(.top, FactoryDesign.glassLineStrong)
        .factoryLine(.bottom, FactoryDesign.glassLineStrong)
        .padding(.top, 24)
    }

    /// With nothing written yet, the button leads to the field.
    private func send() {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { isWriting = true } else { submit() }
    }
}

/// The line under a selected work or an approval: 「01 への指示」, the field, 「指示する →」.
struct FactoryInstructionBar: View {
    let label: String
    let prompt: String
    let button: String
    var isEnabled = true
    /// False when the request was refused; the words stay in the field then.
    let submit: (String) -> Bool
    @State private var text = ""
    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(spacing: 16) {
            Text(label).font(.harness(size: 11)).tracking(2.4).foregroundStyle(.white).fixedSize()
            FactoryField(prompt: prompt, text: $text, lineLimit: 1...4)
                .focused($isWriting).onSubmit(send)
            Button(button, action: send).buttonStyle(.factoryMain).disabled(!isEnabled)
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        guard isEnabled else { return }
        if trimmed.isEmpty { isWriting = true } else if submit(trimmed) { text = "" }
    }
}

/// 画面を見る → 操作を決める → 実行する: what has been reached is white.
struct FactorySteps: View {
    let steps: [(name: String, isReached: Bool)]
    var note: String?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 { Text("→").foregroundStyle(FactoryDesign.arrow) }
                Text(step.name).foregroundStyle(step.isReached ? Color.white : FactoryDesign.caption)
            }
            if let note { Text(note).foregroundStyle(FactoryDesign.muted).padding(.leading, 6) }
        }
        .font(.harness(size: 11)).tracking(1.1).lineLimit(1)
    }
}

/// A square that is filled when on; the label follows it.
struct FactoryToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                Rectangle().strokeBorder(FactoryDesign.boxLine, lineWidth: 1)
                    .background { Rectangle().fill(configuration.isOn ? Color.white : .clear).padding(3) }
                    .frame(width: 12, height: 12)
                configuration.label.multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "オン" : "オフ")
    }
}

extension View {
    /// What holds for everything of a window or a sheet unless it says otherwise: black, the light face, words as buttons.
    func factoryWindow() -> some View {
        background(FactoryDesign.black.ignoresSafeArea())
            .foregroundStyle(FactoryDesign.text)
            .font(.harness(.body))
            .buttonStyle(.factoryLink)
            .labelStyle(.titleOnly)
            .toggleStyle(FactoryToggleStyle())
            .tint(FactoryDesign.live)
            .preferredColorScheme(.dark)
    }
}
