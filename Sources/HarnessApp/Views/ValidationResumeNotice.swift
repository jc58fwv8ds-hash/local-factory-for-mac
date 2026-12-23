import HarnessCore
import SwiftUI

struct ValidationResumeNotice: View {
    let checkpoint: ProjectOperationCheckpoint
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        InspectorNotice(title: "中断したプロジェクト検証", state: checkpoint.updatedAt.factoryAgo, lines: [
            "前回の検証は終わる前に止まりました。検証画面で保存済みの記録を確認してから、検証し直せます。",
            "再開用の記録と詳しい検証結果は別に管理しています。",
        ]) {
            Button("再検証する", action: onResume)
            Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }
}
