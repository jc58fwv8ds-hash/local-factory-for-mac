import HarnessCore
import SwiftUI

struct ReplySuggestionsView: View {
    let store: WorkspaceStore
    @State private var pendingReplacement: ReplySuggestion?

    private var session: ReplySuggestionSession { store.replySuggestions }

    var body: some View {
        FactoryEntry(label: "Next — 次の頼み方", isLast: true) {
            Text(session.isLoading
                 ? "この会話に合う頼み方を考えています。待たずに下の欄から送っても大丈夫です。"
                 : "案を選ぶと下の入力欄に入ります。書き足して送っても、自分の言葉で頼んでも大丈夫。")
                .font(.harness(size: 12.5)).lineSpacing(5).foregroundStyle(FactoryDesign.caption)
            if let message = session.message {
                Text(message).factoryCaption().padding(.top, 8)
            }
            if !session.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(session.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        row(suggestion, number: index + 1)
                    }
                }
                .padding(.top, 12)
                Text("ローカルAIが考えた未送信の案です。選ぶだけでは作業や変更は実行しません。").factoryCaption().padding(.top, 10)
            }
            FactoryLinks {
                if session.isLoading {
                    Button("候補づくりを止める", action: session.cancel)
                        .accessibilityIdentifier(HarnessAccessibilityID.replySuggestionsCancel)
                } else {
                    Button(session.suggestions.isEmpty ? "案をいくつか出す" : "別の案を出す") {
                        store.generateReplySuggestions()
                    }
                    .accessibilityIdentifier(HarnessAccessibilityID.replySuggestionsGenerate)
                }
            }
        }
        .confirmationDialog("入力中の文章を、この案に置き換える？", isPresented: Binding(
            get: { pendingReplacement != nil },
            set: { if !$0 { pendingReplacement = nil } }
        ), titleVisibility: .visible) {
            if let pendingReplacement {
                Button("この案に置き換える") {
                    store.useReplySuggestion(pendingReplacement.id, replacingDraft: true)
                    self.pendingReplacement = nil
                }
                Button("入力中の文章を残す", role: .cancel) { self.pendingReplacement = nil }
            }
        } message: {
            Text("今の入力を残したい場合はキャンセルしてね。置き換えても、送るまでは作業を始めません。")
        }
    }

    private func row(_ suggestion: ReplySuggestion, number: Int) -> some View {
        let isInComposer = store.instruction == suggestion.instruction
        return Button {
            if store.useReplySuggestion(suggestion.id) == .confirmationRequired {
                pendingReplacement = suggestion
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(String(format: "%02d", number)).font(.harness(size: 10)).tracking(2)
                    .foregroundStyle(FactoryDesign.muted).frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: suggestion.title).font(.harness(size: 13)).foregroundStyle(isInComposer ? .white : FactoryDesign.rowText)
                    Text(verbatim: suggestion.instruction).font(.harness(size: 12.5)).lineSpacing(4).foregroundStyle(FactoryDesign.bodyDim)
                    Text(verbatim: suggestion.effect).factoryCaption()
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 14)
                Text(isInComposer ? "入力欄に入っています" : "入力欄へ")
                    .font(.harness(size: 11)).tracking(1.6).foregroundStyle(isInComposer ? .white : FactoryDesign.link)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .factoryLine(.top)
            .rowHover()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(HarnessAccessibilityID.replySuggestion(suggestion.id))
        .accessibilityHint("選ぶと入力欄に入ります。送信はしません。")
    }
}
