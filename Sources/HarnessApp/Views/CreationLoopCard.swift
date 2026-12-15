import HarnessCore
import SwiftUI

struct CreationLoopCard: View {
    @Bindable var store: WorkspaceStore

    private var readiness: CreationCompletionReadiness {
        CreationCompletionPolicy.readiness(for: store.project)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InspectorLabel(title: "LOOP")

            Picker(
                "方式",
                selection: Binding(
                    get: { store.project.creationLoop.reviewMode },
                    set: { store.setCreationLoopReviewMode($0) }
                )
            ) {
                ForEach(CreationLoopReviewMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityIdentifier(HarnessAccessibilityID.creationLoopMode)


            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.project.creationLoop.phase.displayName)
                        .font(.harness(size: 12.5, weight: .light))
                        .foregroundStyle(FactoryDesign.text)
                    Text("サイクル \(store.project.creationLoop.iteration)")
                        .font(.harness(size: 11, weight: .light).monospacedDigit())
                        .foregroundStyle(FactoryDesign.muted)
                }
                Spacer()
                if CreationCompletionPolicy.canOfferCompletion(
                    for: store.project.creationLoop.phase
                ) {
                    Button("完成として終了") { store.completeCreationLoop() }
                        .buttonStyle(.plain)
                        .font(.harness(size: 11.5, weight: .light)).tracking(1.4)
                        .foregroundStyle(readiness.isReady ? Color.white : FactoryDesign.muted)
                        .hoverGrainShake()
                        .disabled(!readiness.isReady)
                        .accessibilityIdentifier(HarnessAccessibilityID.creationLoopComplete)
                }
            }

            if CreationCompletionPolicy.canOfferCompletion(
                for: store.project.creationLoop.phase
            ), let guidance = readiness.guidance {
                DisclosureGroup("詳細") {
                    Text(guidance).font(.harness(.caption)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.harness(.caption))
            }
        }
        .inspectorCard()
    }
}
