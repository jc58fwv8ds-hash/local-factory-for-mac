import SwiftUI

struct SafetyRow: View {
    let title: String
    let isAutomatic: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isAutomatic
                ? "checkmark.circle.fill"
                : "person.crop.circle.badge.questionmark")
                .foregroundStyle(isAutomatic ? .green : .orange)
            Text(title)
                .font(.harness(.caption))
            Spacer()
            Text(isAutomatic ? "自動" : "要承認")
                .font(.harness(.caption2, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Inspector sections are hairline-separated lists, not boxed cards
    /// (mock grammar; also keeps the folded-by-default column quiet when open).
    func inspectorCard() -> some View {
        self
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }
}

/// Small tracked section label shared by inspector sections.
struct InspectorLabel: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.harness(size: 11, weight: .light)).tracking(3)
            .foregroundStyle(FactoryDesign.muted)
    }
}
