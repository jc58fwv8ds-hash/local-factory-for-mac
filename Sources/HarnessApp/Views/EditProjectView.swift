import HarnessCore
import SwiftUI

struct EditProjectView: View {
    let record: ProjectRecord
    let onSave: (ProjectDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProjectDraft

    init(record: ProjectRecord, onSave: @escaping (ProjectDraft) -> Void) {
        self.record = record
        self.onSave = onSave
        _draft = State(initialValue: ProjectDraft(project: record.project))
    }

    var body: some View {
        FactorySheet(eyebrow: "Projects — Edit", title: "プロジェクト情報",
                     sub: "名前、説明、対象端末、現在の制作ステージを変更できます。", onClose: { dismiss() }) {
            ProjectFormFields(draft: $draft, showsStage: true)
        } footer: {
            if let sourceLocation = record.sourceLocation {
                Text(sourceLocation).factoryCaption().lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button("保存 →") {
                onSave(draft)
                dismiss()
            }
            .buttonStyle(.factoryMain)
            .keyboardShortcut(.defaultAction)
            .disabled(!draft.isValid)
        }
        .frame(width: 640, height: 640)
    }
}
