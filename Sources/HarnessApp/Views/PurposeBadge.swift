import HarnessCore
import SwiftUI

/// The mark of a model option with fewer safety limits (2026-10-19, the user's request: easy to tell apart). The words
/// come from the option's `badge` in the local catalog; the app only shows them, always in the same outlined form.
struct PurposeBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.harness(size: 10)).tracking(1)
            .foregroundStyle(FactoryDesign.failed)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay { Rectangle().strokeBorder(FactoryDesign.failed, lineWidth: 1) }
            .accessibilityLabel("注意: \(text)")
    }
}

/// In the composer's lower row: the model the chosen purpose will use.
struct PurposeModelChip: View {
    let purpose: ComposerPurpose
    let settings: PurposeModelSettings

    var body: some View {
        if let option = modelPurpose.flatMap(settings.chosen) {
            Text(option.label.components(separatedBy: "(").first ?? option.label)
                .font(.harness(size: 11)).tracking(1.1).foregroundStyle(FactoryDesign.muted).lineLimit(1)
                .help(option.note ?? option.label)
        }
    }

    private var modelPurpose: ModelPurpose? {
        switch purpose {
        case .conversation: .conversation
        case .writing: .writing
        case .image: .image
        case .video: .video
        }
    }
}
