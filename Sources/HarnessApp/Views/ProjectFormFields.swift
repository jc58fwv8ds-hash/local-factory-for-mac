import HarnessCore
import SwiftUI

struct ProjectFormFields: View {
    @Binding var draft: ProjectDraft
    let showsStage: Bool

    var body: some View {
        FactoryEntry(label: "Project — 名前と内容", spacing: 20) {
            FactoryFormField(label: "プロジェクト名", text: $draft.name)
                .accessibilityIdentifier(HarnessAccessibilityID.projectFormName)
            FactoryFormField(label: "どんなものを作りますか？", text: $draft.summary, lineLimit: 2...4)
                .accessibilityIdentifier(HarnessAccessibilityID.projectFormSummary)
        }
        FactoryEntry(label: "Target — 対象", isLast: !showsStage) {
            HStack(spacing: 26) {
                ForEach(TargetPlatform.allCases) { target in
                    Toggle(target.rawValue, isOn: isTarget(target)).font(.harness(size: 13))
                }
            }
        }
        if showsStage {
            FactoryEntry(label: "Stage — 制作ステージ", isLast: true) {
                HStack(spacing: 22) {
                    ForEach(ProjectStage.allCases) { stage in
                        Button(stage.rawValue) { draft.stage = stage }
                            .buttonStyle(.factoryMode(isSelected: draft.stage == stage))
                            .accessibilityAddTraits(draft.stage == stage ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func isTarget(_ target: TargetPlatform) -> Binding<Bool> {
        Binding(get: { draft.targets.contains(target) }) { isOn in
            draft.targets.removeAll { $0 == target }
            if isOn { draft.targets.append(target) }
        }
    }
}
