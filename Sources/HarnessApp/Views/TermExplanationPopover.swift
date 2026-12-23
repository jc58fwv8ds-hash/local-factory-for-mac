import SwiftUI

struct TermExplanationPopover: View {
    @Bindable var display: TermExplanationDisplay
    let onHover: (Bool) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(display.word)
                    .font(.harness(size: 14)).foregroundStyle(.white)
                    .lineLimit(2)
                    .accessibilityIdentifier(HarnessAccessibilityID.termExplanation)
                Spacer(minLength: 0)
                Button("閉じる", action: onClose)
                    .accessibilityLabel("解説を閉じる")
            }
            Text(display.body)
                .font(.harness(size: 12.5)).lineSpacing(6)
                .foregroundStyle(display.isLoading ? FactoryDesign.caption : FactoryDesign.bodyText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 320, alignment: .leading)
        .factoryWindow()
        .onHover(perform: onHover)
    }
}
