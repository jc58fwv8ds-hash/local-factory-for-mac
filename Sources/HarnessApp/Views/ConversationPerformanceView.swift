import HarnessCore
import SwiftUI

struct ConversationPerformanceView: View {
    let performance: ConversationPerformance

    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(isOpen ? "この返答の待ち時間 —" : "この返答の待ち時間 +") { isOpen.toggle() }
                .buttonStyle(.factoryLink(FactoryDesign.dim))
                .accessibilityIdentifier(HarnessAccessibilityID.responsePerformance)
            if isOpen {
                ForEach(Array(performance.attempts.enumerated()), id: \.offset) { index, timing in
                    if performance.attempts.count > 1 {
                        Text(index == 0 ? "最初の回答" : "考え直した回答").factoryCaption().padding(.top, 10)
                    }
                    FactoryValueLine(name: "回答が出始めるまで", value: seconds(timing.firstContentSeconds))
                    FactoryValueLine(name: "その後の受信", value: seconds(timing.receivingSeconds))
                    FactoryValueLine(name: "AIへ渡した文章", value: "\(timing.promptCharacters)文字")
                    promptComposition(timing.promptComposition)
                }
                Text("この返答で実測した時間です。接続やモデルの読み込みも含みます。ソースの読み取り・保存時間は含まず、文字数はトークン数ではありません。内訳は本文を保存せず数だけ計測し、アプリを閉じると消えます。")
                    .factoryCaption().lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
        .padding(.leading, -2).padding(.vertical, 10)
        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
    }

    private func seconds(_ value: Double?) -> String {
        value.map { String(format: "%.1f秒", $0) } ?? "未計測"
    }

    @ViewBuilder
    private func promptComposition(_ composition: InferencePromptComposition) -> some View {
        Text("入力の内訳（\(composition.messageCount)件）")
            .factoryCaption().padding(.top, 10)
        FactoryValueLine(name: "Local Factoryの方針", value: "\(composition.systemCharacters)文字")
        FactoryValueLine(name: "ユーザーの会話", value: "\(composition.userCharacters)文字")
        FactoryValueLine(name: "過去のAI回答", value: "\(composition.assistantCharacters)文字")
        FactoryValueLine(name: "ソース引用", value: "\(composition.sourceCharacters)文字")
        if composition.externalReviewCharacters > 0 {
            FactoryValueLine(name: "外部レビュー引用", value: "\(composition.externalReviewCharacters)文字")
        }
    }
}
