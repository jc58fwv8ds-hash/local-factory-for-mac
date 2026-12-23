import HarnessExecution
import SwiftUI

struct ValidationRecoveryNotice: View {
    let status: ValidationRecoveryStatus

    var body: some View {
        FactoryAttention(title: "前回の検証記録", lines: [
            status.explanation,
            status == .unresolved ? "別の検証が動いていないことを確認してから、再検証してください。" : nil,
            "これは保存済み記録の照合です。新しいビルドやテストは実行していません。"
        ].compactMap { $0 })
    }
}
