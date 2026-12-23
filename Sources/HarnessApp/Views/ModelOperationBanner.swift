import SwiftUI

/// The download that runs, or how the last one ended.
struct ModelOperationBanner: View {
    @Bindable var manager: ModelManagerStore

    var body: some View {
        if manager.isInstalling, let message = manager.operationMessage {
            VStack(alignment: .leading, spacing: 8) {
                FactoryProgress(share: manager.acquisitionProgress?.fraction, text: [message, percent].compactMap { $0 }.joined(separator: "　"))
                Text(manager.acquisitionProgress?.status ?? "ダウンロード中も他のプロジェクト情報は確認できます。").factoryCaption()
                if manager.canStopInstallation {
                    FactoryLinks { Button("止める") { manager.stopInstallation() } }
                }
            }
        } else if let error = manager.errorMessage {
            VStack(alignment: .leading, spacing: 8) {
                FactoryAttention(title: "モデルの操作に失敗しました", lines: [error], isFailure: true).textSelection(.enabled)
                FactoryLinks { Button("閉じる") { manager.errorMessage = nil } }
            }
        } else if let message = manager.operationMessage {
            Text("✓ \(message)").factoryBody()
        }
    }

    private var percent: String? { manager.acquisitionProgress?.fraction.map { "\(Int($0 * 100))%" } }
}
