import HarnessCore
import SwiftUI

struct PhysicalDeviceView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: PhysicalDeviceSession
    @State private var isConfirmingRun = false
    private let rootPath: String
    private let opener: any XcodeProjectOpening

    init(
        rootPath: String,
        provider: any PhysicalDeviceProviding,
        opener: any XcodeProjectOpening
    ) {
        self.rootPath = rootPath
        self.opener = opener
        _session = State(
            initialValue: PhysicalDeviceSession(rootPath: rootPath, provider: provider)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            FactoryScreen {
                FactoryHead(eyebrow: "Device — iPhone", title: "実機で確認", sub: Text("接続、無料署名、インストール、起動を続けて確かめる")) {
                    Button("閉じる") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                FactoryEntry(label: "Signing — 無料署名") {
                    Text("Apple Accountのパスワード、「このコンピュータを信頼」、Developer Modeは本人が入力・確認します。認証情報は取得も保存もしません。無料のプロファイルはふつう7日ごとに署名し直します。").factoryBody(dim: true)
                }
                content
                feedback.padding(.vertical, 18)
            }
            footer
        }
        .frame(minWidth: 800, minHeight: 650)
        .task {
            if session.devices.isEmpty && !session.isBusy {
                session.refresh()
            }
        }
        .onDisappear { session.stop() }
        .confirmationDialog(
            "無料の開発用署名でiPhoneへ実行しますか？",
            isPresented: $isConfirmingRun,
            titleVisibility: .visible
        ) {
            Button("署名・インストール・起動を実行") {
                session.runSelected()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("XcodeがPersonal Team用の証明書・App ID・プロファイルを作成または更新する場合があります。公開や課金は行いません。")
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.phase == .loading && session.devices.isEmpty {
            FactoryProgress(text: "接続中のiPhoneと署名設定を確認しています").padding(.vertical, 26)
        } else if session.devices.isEmpty {
            FactoryEntry(label: "Device — 端末", isLast: true) {
                Text("接続中のiPhoneがありません。USBでつなぎ、ロックを外して「信頼」を許可してから確認し直してください。").factoryBody(dim: true)
            }
        } else {
            FactoryEntry(label: "Device — 端末") {
                ForEach(session.devices) { device in
                    Button { session.selectDevice(device.id) } label: {
                        FactoryIndexLine(title: device.name, state: "\(device.modelName)・iOS \(device.osVersion)",
                                         tone: device.id == session.selectedDeviceID ? .normal : .done, stateWidth: 200)
                    }
                    .buttonStyle(.plain)
                    .rowHover()
                    .accessibilityAddTraits(device.id == session.selectedDeviceID ? .isSelected : [])
                }
            }
            readiness
        }
    }

    @ViewBuilder
    private var readiness: some View {
        if session.phase == .inspecting || session.readiness == nil {
            FactoryProgress(text: "実行の条件を確認しています").padding(.vertical, 26)
        } else if let readiness = session.readiness {
            FactoryEntry(label: "Check — 実行の準備", isLast: true, note: readiness.canRun ? "準備ができています" : "設定が必要です") {
                ForEach(DevicePreparationCheck.allCases, id: \.self) { check in
                    let current = readiness.preparation.map { $0.isCurrent(for: $0.deviceIdentifier) } == true
                    line(check.title, current ? readiness.preparation?.state(for: check).displayName ?? "未確認" : "再確認が必要",
                         current && readiness.preparation?.state(for: check) == .met)
                }
                line("iOSアプリ", "\(readiness.project.containerName) / \(readiness.project.scheme)", readiness.project.isIOSApplication)
                line("Automatic Signing", signingDetail(readiness.project.signingStyle), readiness.project.signingStyle == .automatic)
                line("Personal Team", readiness.project.hasDevelopmentTeam ? "選択済み" : "実行時に自動で設定",
                     !readiness.requirements.contains(.selectDevelopmentTeam))
                line("Bundle Identifier", readiness.project.bundleIdentifier ?? "未設定", readiness.project.hasUsableBundleIdentifier)
                Text(readiness.preparation?.summary() ?? "端末の接続と開発準備の状態は確認していません。").factoryCaption().padding(.top, 10)
                if readiness.requirements.contains(where: { $0 != .verifyDeviceState }) {
                    setupGuide(requirements: readiness.requirements).padding(.top, 18)
                }
            }
        }
    }

    private func line(_ title: String, _ detail: String, _ isReady: Bool) -> some View {
        FactoryIndexLine(title: title, state: detail, tone: isReady ? .done : .normal, stateWidth: 200)
            .accessibilityValue(isReady ? "確認済み" : "確認が必要")
    }

    private func setupGuide(requirements: [PhysicalDeviceSetupRequirement]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryAttention(title: "無料署名の初回設定", lines: [
                "1. Xcode > Settings > AccountsでApple Accountを追加",
                "2. アプリTarget > Signing & CapabilitiesでAutomatically manage signingを有効にする",
                "3. Teamに自分のPersonal Teamを選び、警告が消えたら再確認",
                "いま必要: \(requirements.map(\.title).joined(separator: "・"))",
            ])
            FactoryLinks {
                Button("Xcodeでプロジェクトを開く", action: openXcode)
                    .accessibilityIdentifier(HarnessAccessibilityID.physicalDeviceOpenXcode)
            }
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if session.phase == .running {
            FactoryProgress(text: session.runStage?.displayName ?? "実機での実行を準備しています")
        } else if let error = session.errorMessage {
            FactoryAttention(title: "うまくいきませんでした", lines: [error], isFailure: true)
        } else if let report = session.runReport {
            FactoryAttention(title: "\(report.productName)を\(report.deviceName)で起動しました")
        } else if let status = session.statusMessage {
            Text(status).factoryCaption()
        }
    }

    private var footer: some View {
        HStack(spacing: 22) {
            Text("端末ID・Team ID・ビルドログは保存しません").factoryCaption()
            Spacer(minLength: 0)
            Button("確認し直す") { session.refresh() }
                .disabled(session.isBusy)
                .accessibilityIdentifier(HarnessAccessibilityID.physicalDeviceRefresh)
            Button("iPhoneで実行") { isConfirmingRun = true }.buttonStyle(.factoryMain)
                .disabled(session.isBusy || session.readiness?.canRun != true)
                .accessibilityIdentifier(HarnessAccessibilityID.physicalDeviceRun)
        }
        .padding(.horizontal, 30).padding(.vertical, 18)
        .factoryLine(.top)
    }

    private func openXcode() {
        do {
            try opener.openXcodeProject(rootPath: rootPath)
        } catch {
            session.present(error: error)
        }
    }

    private func signingDetail(_ style: XcodeSigningStyle) -> String {
        switch style {
        case .automatic: "有効"
        case .manual: "ManualからAutomaticへ変更が必要"
        case .unknown: "設定を確認できません"
        }
    }
}
