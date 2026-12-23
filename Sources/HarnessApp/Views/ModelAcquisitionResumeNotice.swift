import HarnessCore
import SwiftUI

struct ModelAcquisitionResumeNotice: View {
    let checkpoint: ModelAcquisitionCheckpoint
    let canResume: Bool
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FactoryAttention(title: "中断したモデル取得", lines: [
                "\(checkpoint.request.displayName) ／ \(checkpoint.request.runtime.rawValue) ／ \(checkpoint.updatedAt.formatted(.relative(presentation: .named)))",
                canResume ? "ランタイム側の取得済みデータを利用して再実行します。"
                    : "\(checkpoint.request.runtime.rawValue) が見つかりません。再導入後に再開できます。"
            ])
            FactoryLinks {
                Button("取得を再開", action: onResume).disabled(!canResume)
                Button("記録を破棄", action: onDiscard).buttonStyle(.factoryLink(FactoryDesign.quiet))
            }
        }
    }
}
