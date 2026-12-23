import HarnessCore
import SwiftUI

struct ExternalReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: ExternalReviewSession
    let onImport: (String) -> Void

    init(
        project: HarnessProject,
        rootPath: String,
        report: ProjectValidationReport,
        analysis: BuildFailureAnalysis?,
        sourceProvider: any ProjectSourceContextProviding,
        handoff: any ExternalReviewHandoffProviding,
        onImport: @escaping (String) -> Void
    ) {
        _session = State(
            initialValue: ExternalReviewSession(
                project: project,
                rootPath: rootPath,
                report: report,
                analysis: analysis,
                sourceProvider: sourceProvider,
                handoff: handoff
            )
        )
        self.onImport = onImport
    }

    var body: some View {
        FactorySheet(eyebrow: "Review", title: "通常ChatGPTで追加レビュー",
                     sub: "送信内容を確認し、結果をLocal Factoryへ戻す手動連携です。", onClose: { dismiss() }) {
            FactoryEntry(label: "Privacy — 自動送信しません") {
                Text("成果物と検査結果は下で確認できます。資格情報らしき行と絶対パスを除外し、あなたがボタンを押したときだけクリップボードへコピーします。ChatGPT側での送信もあなたが行います。")
                    .factoryBody().accessibilityIdentifier(HarnessAccessibilityID.externalReview)
            }
            packetSection
            FactoryEntry(label: "Reply — ChatGPTの回答を戻す", isLast: true, spacing: 12) {
                Text("ChatGPTの回答をここへ貼り付けると、Local Factoryの会話履歴へ修正案として取り込みます。ファイルは変更しません。").factoryBody(dim: true)
                TextEditor(text: $session.importedResponse)
                    .font(.harness(size: 13)).lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 130)
                    .padding(7)
                    .overlay(Rectangle().stroke(FactoryDesign.glassLineStrong))
                    .accessibilityIdentifier(HarnessAccessibilityID.externalReviewResponse)
            }
        } footer: {
            Button("依頼文だけコピー") { session.copyReviewRequest() }
                .disabled(session.packet == nil)
            if let message = session.handoffMessage { Text(message).factoryCaption() }
            Spacer(minLength: 0)
            Button("コピーしてChatGPTを開く") { session.copyAndOpenChatGPT() }
                .disabled(session.packet == nil)
                .accessibilityIdentifier(HarnessAccessibilityID.externalReviewOpen)
            Button("回答をLocal Factoryへ取り込む") {
                onImport(session.importedResponse)
                dismiss()
            }
            .buttonStyle(.factoryBox)
            .disabled(!session.canImport)
            .accessibilityIdentifier(HarnessAccessibilityID.externalReviewImport)
        }
        .frame(minWidth: 820, minHeight: 680)
        .task { await session.prepare() }
    }

    private var packetSection: some View {
        FactoryEntry(label: "Request — レビュー依頼文", spacing: 10) {
            if session.isPreparing {
                FactoryProgress(text: "成果物と検査結果から安全なレビュー包を作っています")
            } else if let packet = session.packet {
                ScrollView([.horizontal, .vertical]) {
                    Text(packet.content)
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(FactoryDesign.link)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 180, maxHeight: 260)
                .padding(10)
                .overlay(Rectangle().stroke(FactoryDesign.glassLine))
                Text([
                    "\(packet.includedSourceFileCount)ファイル", "\(packet.content.count)文字",
                    packet.redactedLineCount > 0 ? "\(packet.redactedLineCount)行を除外" : nil,
                    packet.wasTruncated ? "容量上限で一部省略" : nil
                ].compactMap { $0 }.joined(separator: "　")).factoryCaption()
            }
            if let warning = session.preparationWarning {
                FactoryAttention(title: "依頼文について", lines: [warning])
            }
        }
    }
}
