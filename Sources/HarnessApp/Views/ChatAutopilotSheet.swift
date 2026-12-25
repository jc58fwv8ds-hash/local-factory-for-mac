import HarnessCore
import SwiftUI

/// 「書き込み先を選ぶ」: where AUTOPILOT asked for in a chat writes (2026-12-23). The projects that are there come first, a new
/// one last. Only the button at the bottom starts, with the folder it writes to beside it, and Return does not press it:
/// the Return that sent the words must not run on into it.
struct ChatAutopilotSheet: View {
    let store: WorkspaceStore
    @Bindable var choice: AutopilotDestinationChoice

    private static let shown = 3

    var body: some View {
        FactorySheet(eyebrow: "Chat — Autopilot", title: "書き込み先を選ぶ",
                     sub: "下のボタンで始めるまで、何も書き込みません。", onClose: { store.closeAutopilotChoice() }) {
            request
            existing
            if !choice.continues { new }
        } footer: {
            if let problem = choice.problem {
                Text(problem).font(.harness(size: 12)).foregroundStyle(FactoryDesign.failed)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let path = choice.destinationPath {
                // 2026-12-25: a name-similar project was once pre-selected and this line was truncated small and dim;
                // the full path, not just the name, is what tells apart a look-alike from the one actually meant.
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.destination == .new ? "ここに新しく作ります" : "ここに書き込みます").factoryCaption()
                    Text(path).font(.harness(size: 13)).tracking(0.3).foregroundStyle(FactoryDesign.text)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
            Button(startTitle) { store.startChatAutopilot(choice) }
                .buttonStyle(.factoryMain)
                .disabled(!choice.canStart)
                .fixedSize()
                .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotStart)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotSheet)
        .frame(width: 700, height: 780)
    }

    private var startTitle: String {
        switch choice.destination {
        case .project: "「\(shortened(choice.chosen?.name ?? ""))」に書き込む →"
        case .new: "新しく作って始める →"
        case nil: "書き込み先を選んでください"
        }
    }

    private func shortened(_ name: String) -> String { name.count > 18 ? name.prefix(17) + "…" : name }

    // MARK: - What was asked

    private var request: some View {
        FactoryEntry(label: "Request — 依頼", spacing: 6) {
            Text(choice.typed).factoryBody().lineLimit(4)
            if choice.continues {
                Text(carriesOn).factoryCaption().lineLimit(2)
            } else if choice.pointsBack {
                Text("このチャットの内容も渡します：\(choice.subject.replacingOccurrences(of: "\n", with: " "))").factoryCaption().lineLimit(2)
            }
            if choice.pictures > 0 { Text("画像 \(choice.pictures) 枚も渡します。").factoryCaption() }
            if !choice.leftOut.isEmpty {
                Text("AUTOPILOT には渡さず、入力欄に残します：\(choice.leftOut.joined(separator: "、"))").factoryCaption().lineLimit(2)
            }
        }
    }

    private var carriesOn: String {
        let asked = choice.chosen.map { AutopilotRequests.shared.asked(projectID: $0.id) } ?? ""
        return asked.isEmpty ? "前回の続きから進めます。" : "前回の依頼の続きから進めます：\(asked.replacingOccurrences(of: "\n", with: " "))"
    }

    // MARK: - The projects that are there

    @ViewBuilder private var existing: some View {
        // The chosen one is never behind the fold.
        let first = choice.candidates.prefix(Self.shown)
        let rest = choice.candidates.dropFirst(Self.shown)
        FactoryEntry(label: "Existing — 既存のプロジェクト", isLast: choice.continues, note: choice.candidates.isEmpty ? nil : "\(choice.candidates.count) 件") {
            if choice.candidates.isEmpty {
                Text("ソースフォルダのあるプロジェクトは、まだありません。").factoryCaption()
            }
            ForEach(first) { row($0) }
            if !rest.isEmpty {
                FactoryFold(title: "ほか \(rest.count) 件", isOpen: rest.contains { $0.id == choice.chosen?.id }) {
                    VStack(alignment: .leading, spacing: 0) { ForEach(Array(rest)) { row($0) } }
                }
                .padding(.top, 10)
            }
        }
    }

    private func row(_ candidate: AutopilotDestinationChoice.Candidate) -> some View {
        AutopilotDestinationRow(
            name: candidate.name, summary: candidate.summary, path: (candidate.path as NSString).abbreviatingWithTildeInPath,
            state: !candidate.isAvailable ? "フォルダが見つかりません"
                : [candidate.isLinked ? "前回の書き込み先" : nil, candidate.isSimilar ? "似た依頼" : nil].compactMap { $0 }.joined(separator: "・"),
            isSelected: choice.destination == .project(candidate.id)) { choice.choose(.project(candidate.id)) }
            .disabled(!candidate.isAvailable)
            .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotCandidate(candidate.id))
    }

    // MARK: - A new one

    private var new: some View {
        FactoryEntry(label: "New — 新規", isLast: true) {
            AutopilotDestinationRow(name: "新しいプロジェクトを作る", summary: "iPhone アプリの雛形から作り始めます。",
                                    path: "", state: "", isSelected: choice.destination == .new) { choice.choose(.new) }
                .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotNew)
            if choice.destination == .new {
                VStack(alignment: .leading, spacing: 18) {
                    if let twin = choice.twin { similar(twin) }
                    HStack(alignment: .top, spacing: 24) {
                        FactoryFormField(label: "名前", text: Binding(get: { choice.name }, set: { choice.rename($0) }))
                            .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotName)
                        FactoryFormField(label: "フォルダ名（英数字）", text: Binding(get: { choice.folderName }, set: { choice.renameFolder($0) }))
                            .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotFolderName)
                    }
                    place
                }
                .padding(.top, 16)
            }
        }
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(choice.chosenParent == nil ? "置き場所　Local Factory のプロジェクト用フォルダ" : "置き場所").factoryCaption()
            HStack(spacing: 18) {
                Text(choice.folderPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "まだ選んでいません")
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer(minLength: 0)
                Button("変更") { store.chooseAutopilotParent(for: choice) }
                    .buttonStyle(.factoryLink)
                    .accessibilityLabel("置き場所を変更")
                    .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotPlace)
            }
            .factoryLine(.bottom, FactoryDesign.glassLineStrong)
            if let problem = choice.newProblem {
                Text(problem).font(.harness(size: 11)).foregroundStyle(FactoryDesign.failed)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
        }
        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
    }

    /// The same thing twice is what makes the list grow, so a second one is made only on purpose.
    private func similar(_ twin: AutopilotDestinationChoice.Candidate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FactoryAttention(title: "似たプロジェクトがもうあります",
                             lines: ["「\(twin.name)」に書き込めば、同じものが増えません。" + (twin.isAvailable ? "" : "ただし、そのフォルダが見つかりません。")])
            HStack(spacing: 22) {
                if twin.isAvailable {
                    Button("「\(shortened(twin.name))」を書き込み先にする") { choice.choose(.project(twin.id)) }.buttonStyle(.factoryLink(.white))
                }
                Toggle("別のものとして新しく作る", isOn: $choice.confirmsSeparate)
                    .font(.harness(size: 12.5))
                    .accessibilityIdentifier(HarnessAccessibilityID.chatAutopilotSeparate)
            }
            .padding(.leading, 14)
        }
    }
}

/// One place to write to: the selected one in white with a line at its left, as in the project list.
private struct AutopilotDestinationRow: View {
    @Environment(\.isEnabled) private var isEnabled
    let name: String
    let summary: String
    let path: String
    let state: String
    let isSelected: Bool
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(name).font(.harness(size: 13.5)).tracking(0.54)
                            .foregroundStyle(!isEnabled ? FactoryDesign.muted : isSelected ? .white : FactoryDesign.action)
                            .layoutPriority(1)
                        Text(summary).factoryCaption()
                    }
                    if !path.isEmpty { Text(path).factoryCaption().truncationMode(.middle) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(state).font(.harness(size: 11)).tracking(1.1)
                    .foregroundStyle(isEnabled ? .white : FactoryDesign.muted).padding(.top, 2)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
        .overlay(alignment: .leading) { if isSelected { Rectangle().fill(.white).frame(width: 1).offset(x: -14) } }
        .factoryLine(.bottom)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
