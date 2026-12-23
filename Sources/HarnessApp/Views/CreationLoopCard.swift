import HarnessCore
import SwiftUI

struct CreationLoopCard: View {
    @Bindable var store: WorkspaceStore

    private var readiness: CreationCompletionReadiness {
        CreationCompletionPolicy.readiness(for: store.project)
    }

    private var offersCompletion: Bool {
        CreationCompletionPolicy.canOfferCompletion(for: store.project.creationLoop.phase)
    }

    var body: some View {
        InspectorSection(title: "Loop", state: "サイクル \(store.project.creationLoop.iteration)") {
            Text(store.project.creationLoop.phase.displayName)
                .font(.harness(size: 12.5)).foregroundStyle(FactoryDesign.rowText)
            FactoryChoice(label: "確認の方式", options: CreationLoopReviewMode.allCases.map { ($0, $0.displayName) },
                          selection: Binding(get: { store.project.creationLoop.reviewMode },
                                             set: { store.setCreationLoopReviewMode($0) }))
                .accessibilityIdentifier(HarnessAccessibilityID.creationLoopMode)
            if offersCompletion {
                if let guidance = readiness.guidance { Text(guidance).factoryCaption() }
                Button("完成として終了") { store.completeCreationLoop() }
                    .buttonStyle(.factoryBox)
                    .disabled(!readiness.isReady)
                    .accessibilityIdentifier(HarnessAccessibilityID.creationLoopComplete)
            }
        }
    }
}
