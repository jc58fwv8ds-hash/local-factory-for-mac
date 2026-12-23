import HarnessCore
import SwiftUI

struct ValidationRevisionGuidanceView: View {
    let guidance: ValidationRevisionGuidance
    let reviewMode: CreationLoopReviewMode
    let onRequestExternalReview: () -> Void

    var body: some View {
        FactoryEntry(label: "Guide — 修正ガイド", spacing: 12) {
            guidanceRow(title: "現状", content: guidance.currentState)
            guidanceRow(title: "こう修正する", content: guidance.proposedChange)
            guidanceRow(title: "得られる結果", content: guidance.expectedResult)
            if reviewMode == .chatGPTAssisted {
                Text("成果物と検査結果を確認してから通常ChatGPTへ渡し、別視点の修正案を加えられます。").factoryCaption()
                FactoryLinks { Button("ChatGPTレビューを準備", action: onRequestExternalReview) }
            }
        }
    }

    private func guidanceRow(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).factoryCaption()
            Text(content).factoryBody()
        }
    }
}
