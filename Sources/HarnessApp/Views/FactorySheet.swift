import SwiftUI

/// A sheet over the window: the head of a screen with 閉じる, the content, and what can be done at the bottom.
struct FactorySheet<Content: View, Footer: View>: View {
    let eyebrow: String
    let title: String
    var sub: String?
    let onClose: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            FactoryScreen {
                FactoryHead(eyebrow: eyebrow, title: title, sub: sub.map { Text($0) }) {
                    Button("閉じる", action: onClose).keyboardShortcut(.cancelAction)
                }
                content
            }
            if Footer.self != EmptyView.self {
                HStack(spacing: 22) { footer }
                    .padding(.horizontal, 30).padding(.vertical, 16)
                    .factoryLine(.top)
            }
        }
        .factoryWindow()
    }
}

extension FactorySheet where Footer == EmptyView {
    init(eyebrow: String, title: String, sub: String? = nil, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(eyebrow: eyebrow, title: title, sub: sub, onClose: onClose, content: content) { EmptyView() }
    }
}

/// 「n / 80」 beside a field that has a longest length.
struct FactoryCount: View {
    let count: Int
    let limit: Int

    var body: some View {
        Text("\(count) / \(limit)").factoryCaption().monospacedDigit()
            .foregroundStyle(count <= limit ? FactoryDesign.caption : FactoryDesign.failed)
    }
}

/// A field of a form: its name above, the writing on a line of its own.
struct FactoryFormField: View {
    let label: String
    var prompt = ""
    @Binding var text: String
    var lineLimit: ClosedRange<Int> = 1...1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).factoryCaption()
            FactoryField(prompt: prompt, text: $text, lineLimit: lineLimit)
                .accessibilityLabel(label)
                .padding(.bottom, 9)
                .factoryLine(.bottom, FactoryDesign.glassLineStrong)
        }
        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
    }
}
