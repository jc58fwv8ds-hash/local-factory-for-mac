import SwiftUI

/// Before building: the builder's questions with an answer field each. Blank answers are left to the builder (おまかせ).
struct ChatQuestionsSection: View {
    let change: ChatChange
    @Bindable var store: WorkspaceStore
    @State private var answers: [String] = []

    var body: some View {
        if change.questions.isEmpty {
            FactoryProgress(text: "作り始める前に、読み方で結果が変わる点がないか確かめています")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("作り始める前に確かめたい点です。分かるところだけ答えてください(空欄はおまかせ)。")
                    .factoryBody(dim: true).padding(.bottom, 12)
                ForEach(Array(change.questions.enumerated()), id: \.offset) { index, point in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(String(format: "%02d", index + 1)).font(.harness(size: 10)).tracking(2)
                            .foregroundStyle(FactoryDesign.muted).frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(point.question).font(.harness(size: 13)).lineSpacing(5)
                                .foregroundStyle(FactoryDesign.rowText).textSelection(.enabled)
                            FactoryField(prompt: "答え(例: はい / いいえ、〜です)", text: binding(index))
                                .accessibilityIdentifier(HarnessAccessibilityID.chatQuestionAnswer(index))
                        }
                    }
                    .padding(.vertical, 11)
                    .factoryLine(.top)
                }
                FactoryLinks {
                    Button("この答えで作る") { store.buildWithAnswers(change, answers: answers) }
                        .buttonStyle(.factoryBox).padding(.trailing, 6)
                        .accessibilityIdentifier(HarnessAccessibilityID.chatQuestionBuild)
                    Button("おまかせで作る") { store.buildWithAnswers(change, answers: []) }
                        .accessibilityIdentifier(HarnessAccessibilityID.chatQuestionSkip)
                    Button("やめる", role: .cancel) { store.discardChatChange(change) }
                }
            }
            .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
        }
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(get: { index < answers.count ? answers[index] : "" },
                set: { value in
                    while answers.count <= index { answers.append("") }
                    answers[index] = value
                })
    }
}
