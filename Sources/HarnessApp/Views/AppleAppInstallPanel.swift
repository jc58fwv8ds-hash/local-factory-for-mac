import AppKit
import HarnessCore
import SwiftUI

struct AppleAppInstallPanel: View {
    @Bindable var session: AppleAppLibrarySession
    let onOpenXcode: () -> Void
    let onInstall: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let app = session.selectedApp {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        summary(app)
                        targets(app)
                        if needsSigningSetup(app) || needsAutomaticSigningSetup(app) { signing(app) }
                        activity
                    }
                    .padding(.horizontal, 26).padding(.vertical, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer(app)
            } else {
                Text("一覧からアプリを選ぶと、入れる端末をここで決められます。").factoryBody(dim: true)
                    .padding(.horizontal, 26).padding(.vertical, 30)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func summary(_ app: InstallableAppleApp) -> some View {
        HStack(spacing: 16) {
            AppleAppPicture(app: app, side: 48)
            VStack(alignment: .leading, spacing: 7) {
                Text("Install").factoryLabel()
                Text(app.displayName).font(.harness(size: 18)).foregroundStyle(FactoryDesign.title).lineLimit(2)
            }
        }
    }

    private func targets(_ app: InstallableAppleApp) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Device — 入れる端末").factoryLabel()
            ForEach(AppleAppPlatform.allCases, id: \.self) { platform in
                InstallTargetRow(
                    platform: platform,
                    configuration: app.configuration(for: platform),
                    devices: session.devices(for: platform),
                    selectedDevice: session.selectedDevice(for: platform),
                    isSelected: session.selectedPlatforms.contains(platform),
                    isBusy: session.isBusy,
                    onToggle: { session.toggle(platform) },
                    onSelectDevice: { session.selectDevice($0, for: platform) }
                )
            }
        }
    }

    private func signing(_ app: InstallableAppleApp) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryAttention(title: "無料署名", lines: [needsSigningSetup(app)
                ? "Automatically manage signingとBundle Identifierを確認してください。"
                : "インストール時に無料署名を自動で設定します。パスワードはLocal Factoryへ渡りません。"])
            FactoryLinks { Button("Xcodeで開く", action: onOpenXcode) }
        }
    }

    @ViewBuilder
    private var activity: some View {
        if session.phase == .installing, let platform = session.activePlatform {
            FactoryProgress(text: session.installStage?.displayName(for: platform) ?? "準備しています")
        } else if !session.reports.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(session.reports, id: \.platform) { report in
                    FactoryIndexLine(title: report.platform.displayName, state: "入りました", tone: .done)
                }
            }
        }
    }

    private func footer(_ app: InstallableAppleApp) -> some View {
        HStack(spacing: 14) {
            Text(footerGuidance(app)).factoryCaption().frame(maxWidth: .infinity, alignment: .leading)
            Button(installButtonTitle, action: onInstall).buttonStyle(.factoryMain)
                .disabled(!session.canInstall)
                .accessibilityIdentifier(HarnessAccessibilityID.appLibraryInstall)
        }
        .padding(.horizontal, 26).padding(.vertical, 18)
        .factoryLine(.top)
    }

    /// What blocks the install before it starts. A missing team does not: the install sets it up itself.
    private func needsSigningSetup(_ app: InstallableAppleApp) -> Bool {
        session.installationOrder.contains { platform in
            guard let configuration = app.configuration(for: platform) else { return false }
            return configuration.signingStyle != .automatic
                || !configuration.hasUsableBundleIdentifier
        }
    }

    private func needsAutomaticSigningSetup(_ app: InstallableAppleApp) -> Bool {
        session.installationOrder.contains { platform in
            app.configuration(for: platform)?.hasDevelopmentTeam == false
        }
    }

    private var installButtonTitle: String {
        if session.phase == .installing { return "入れています" }
        return session.installationOrder.count > 1 ? "2台へ入れる" : "入れる"
    }

    private func footerGuidance(_ app: InstallableAppleApp) -> String {
        if session.installationOrder.isEmpty { return "インストールする端末を選択してください" }
        if needsSigningSetup(app) { return session.installBlockReason ?? "署名設定の確認が必要です" }
        if needsAutomaticSigningSetup(app) { return "インストール時に無料署名を自動設定します" }
        let missing = session.installationOrder.filter { session.selectedDevice(for: $0) == nil }
        if !missing.isEmpty {
            return "\(missing.map(\.displayName).joined(separator: "と"))を接続して一覧を更新してください"
        }
        return ""
    }
}

private struct InstallTargetRow: View {
    let platform: AppleAppPlatform
    let configuration: AppleAppBuildConfiguration?
    let devices: [PhysicalAppleDevice]
    let selectedDevice: PhysicalAppleDevice?
    let isSelected: Bool
    let isBusy: Bool
    let onToggle: () -> Void
    let onSelectDevice: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(platform.displayName).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                    Text(statusText).factoryCaption()
                }
            }
            .disabled(configuration == nil || isBusy)
            if isSelected, devices.count > 1 {
                FactoryChoice(label: "端末", options: devices.map { ($0.id, $0.name) }, selection: selectedDeviceBinding)
            }
        }
        .padding(.vertical, 10)
        .factoryLine(.bottom)
    }

    private var statusText: String {
        guard let configuration else { return "このアプリは対応していません" }
        guard let selectedDevice else { return "端末が接続されていません" }
        if configuration.signingStyle != .automatic {
            return "Automatically manage signingが無効です"
        }
        if !configuration.hasDevelopmentTeam {
            return "\(selectedDevice.name)・接続済み（無料署名は自動設定）"
        }
        return "\(selectedDevice.name)・接続済み"
    }

    private var selectedDeviceBinding: Binding<String> {
        Binding(
            get: { selectedDevice?.id ?? devices.first?.id ?? "" },
            set: { value in onSelectDevice(value) }
        )
    }
}
