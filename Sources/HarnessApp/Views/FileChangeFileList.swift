import HarnessCore
import SwiftUI

struct FileChangeFileList: View {
    @Bindable var session: FileChangeSession
    let onEditingTarget: () -> Void
    let onBeginArtifactPlan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("FILES — 編集できるファイル").factoryLabel().lineLimit(1).padding(.bottom, 8)
            Button("新規ファイルを追加") {
                onEditingTarget()
                session.beginNewFile()
            }
            .disabled(isLocked)
            .accessibilityIdentifier(HarnessAccessibilityID.sourceNewFile)
            Button("複数ファイルの計画", action: onBeginArtifactPlan)
                .disabled(isLocked)
                .accessibilityIdentifier(HarnessAccessibilityID.sourceArtifactPlan)

            if session.files.isEmpty {
                Text(session.isLoading ? "ファイルを確認しています" : "編集できるファイルがありません。UTF-8のソースまたは設定ファイルを確認してください。")
                    .factoryCaption().padding(.top, 16)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(session.files) { fileRow($0) }
                    }
                }
                .padding(.top, 14)
            }
            Text("最大500ファイル、各512KB").factoryCaption().padding(.top, 12)
        }
        .padding(.leading, 30).padding(.trailing, 14).padding(.vertical, 18)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private var isLocked: Bool { session.isBusy || session.isLockedByAppliedChange || session.artifactPlan != nil }

    private func fileRow(_ file: EditableSourceFile) -> some View {
        let isSelected = !session.isCreatingNewFile && session.selectedPath == file.relativePath
        return Button {
            onEditingTarget()
            Task { await session.select(file.relativePath) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(file.relativePath)
                    .font(.system(size: 11, design: .monospaced)).lineLimit(2)
                    .foregroundStyle(isSelected ? Color.black : FactoryDesign.rowText)
                Text(ByteCountFormatter.string(fromByteCount: Int64(file.byteCount), countStyle: .file))
                    .font(.harness(size: 10)).foregroundStyle(isSelected ? Color.black.opacity(0.6) : FactoryDesign.muted)
            }
            .padding(.vertical, 9).padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.white : .clear)
            .factoryLine(.bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
