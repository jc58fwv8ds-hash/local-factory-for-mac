import HarnessCore
import SwiftUI

struct FileEditInferenceResumeNotice: View {
    let checkpoint: ProjectOperationCheckpoint
    let onReopen: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        InspectorNotice(title: "中断したファイル変更案", state: checkpoint.updatedAt.factoryAgo,
                        lines: ["途中のAI出力とファイル内容は保存していません。編集画面を開き、現在のソースへ指示を入力し直せます。"]) {
            Button("編集画面を開く", action: onReopen)
            Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }
}
