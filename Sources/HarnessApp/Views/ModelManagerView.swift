import HarnessCore
import SwiftUI

/// The Models screen: what is installed and used, what fits this Mac, which model does which work (a sheet before).
struct ModelManagerView: View {
    @Bindable var store: WorkspaceStore

    private var manager: ModelManagerStore { store.modelManager }

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Models — On this Mac", title: "Models",
                        sub: Text("使用中 \(store.effectiveModel?.displayName ?? "なし")")) {
                HStack(spacing: 18) {
                    Button(manager.isRefreshing ? "確認中" : "更新") { manager.refresh() }
                        .disabled(manager.isRefreshing || manager.isInstalling)
                        .accessibilityIdentifier(HarnessAccessibilityID.modelRefresh)
                    Button("戻る") { store.selectedSection = .home }
                        .accessibilityIdentifier(HarnessAccessibilityID.modelDone)
                }
            }
            .accessibilityIdentifier(HarnessAccessibilityID.modelManager)
            running
            installed
            recommended
            PurposeModelSection()
            HelperNodeSection()
            engines
        }
        .onAppear {
            manager.prepare(preferredRuntime: store.project.selectedModel?.runtime)
            manager.refresh()
        }
        .alert("モデルをインストール", isPresented: isShown(manager.pendingInstallation != nil) { manager.pendingInstallation = nil }) {
            Button("キャンセル", role: .cancel) { manager.pendingInstallation = nil }
            Button(installConfirmationLabel) { manager.confirmInstall() }
        } message: { Text(installConfirmationMessage) }
        .alert("モデルを削除", isPresented: isShown(manager.pendingRemoval != nil) { manager.pendingRemoval = nil }) {
            Button("キャンセル", role: .cancel) { manager.pendingRemoval = nil }
            Button("削除", role: .destructive) { manager.confirmRemoval() }
        } message: { Text("モデル本体をディスクから削除します。プロジェクト記憶や設定は残ります。") }
    }

    private func isShown(_ value: Bool, close: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { value }, set: { if !$0 { close() } })
    }

    // MARK: - A download that runs or was cut off

    @ViewBuilder private var running: some View {
        if let checkpoint = manager.acquisitionCheckpoint, !manager.isInstalling {
            ModelAcquisitionResumeNotice(checkpoint: checkpoint, canResume: manager.canResumeInstallation,
                                         onResume: manager.resumeInstallation, onDiscard: manager.discardAcquisitionCheckpoint)
                .padding(.top, 24)
        }
        ModelOperationBanner(manager: manager).padding(.top, 24)
    }

    // MARK: - Installed

    private var installed: some View {
        FactoryEntry(label: "Installed — インストール済み", note: manager.inventory.models.isEmpty ? nil : "\(manager.inventory.models.count) モデル") {
            if manager.inventory.models.isEmpty {
                Text(manager.isRefreshing ? "モデルを確認しています。"
                    : "まだモデルはありません。下の候補から選ぶと、Local Factory がダウンロードと設定を行います。").factoryBody(dim: true)
            }
            ForEach(Array(manager.inventory.models.enumerated()), id: \.element.id) { index, model in
                InstalledModelRow(number: index + 1, model: model,
                                  isSelected: store.project.selectedModel?.identifier == model.identifier,
                                  select: { store.selectModel(model) }, remove: { manager.requestRemoval(model) })
            }
        }
    }

    // MARK: - Candidates

    private var recommended: some View {
        FactoryEntry(label: "For this Mac — おすすめ", note: manager.hostResourceSummary) {
            if manager.installableRuntimes.isEmpty {
                Text("モデルを動かすには、いまは rem5（既定）・Backburner・Ollama・LM Studio のいずれかが必要です。").factoryBody(dim: true)
            } else {
                HStack(spacing: 14) {
                    Text("インストール先").factoryCaption()
                    FactoryChoice(label: "ランタイム", options: manager.installableRuntimes.map { ($0, $0.rawValue) },
                                  selection: Binding(get: { manager.selectedRuntime }, set: { manager.selectedRuntime = $0 }))
                        .accessibilityIdentifier(HarnessAccessibilityID.modelRuntime)
                }
                .padding(.bottom, 4)
            }
            ForEach(Array(manager.catalog.enumerated()), id: \.element.id) { index, entry in
                let assessment = manager.fitAssessment(for: entry)
                CatalogCard(number: index + 1, entry: entry, assessment: assessment, isInstalled: isInstalled(entry),
                            isBusy: manager.blocksNewInstallation || !assessment.canInstall) { manager.requestInstall(entry) }
            }
            FactoryFold(title: "モデル ID を指定して入れる") {
                FactoryLineField(prompt: manager.selectedRuntime == .ollama
                                 ? "例：hf.co/lmstudio-community/Qwen3.8-27B-GGUF:Q4_K_M" : "モデル ID または Hugging Face URL",
                                 text: Binding(get: { manager.customIdentifier }, set: { manager.customIdentifier = $0 })) {
                    Button("インストール") { manager.requestCustomInstall() }
                        .disabled(manager.blocksNewInstallation || !manager.hasInstallableRuntime)
                }
            }
            .padding(.top, 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(HarnessAccessibilityID.modelResources)
    }

    // MARK: - Engines

    private var engines: some View {
        FactoryEntry(label: "Engines — AI エンジン", isLast: true) {
            ForEach(manager.inventory.runtimes) { report in
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(report.runtime.kind.rawValue).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                        Text(report.detail).factoryCaption()
                    }
                    Spacer(minLength: 0)
                    if report.runtime.isInstalled, report.availability != .ready, report.runtime.kind != .harness {
                        Button("起動") { manager.openRuntime(report.runtime.kind) }
                    }
                    Text(state(report.availability)).font(.harness(size: 11)).tracking(1.1)
                        .foregroundStyle(report.availability == .failed ? FactoryDesign.failed : FactoryDesign.dim)
                }
                .padding(.vertical, 10)
                .factoryLine(.bottom)
            }
        }
    }

    private func state(_ availability: RuntimeAvailability) -> String {
        switch availability {
        case .ready: "使用できます"
        case .installedButStopped: "停止中"
        case .timedOut: "応答なし"
        case .notInstalled: "未導入"
        case .failed: "失敗"
        }
    }

    // MARK: - Words

    private var installConfirmationLabel: String {
        guard let entry = manager.pendingInstallation else { return "ダウンロード" }
        return entry.estimatedSizeGB > 0
            ? "約\(entry.estimatedSizeGB.formatted())GBをダウンロード"
            : "ダウンロード"
    }

    private var installConfirmationMessage: String {
        guard let entry = manager.pendingInstallation else { return "" }
        let sizeMessage = entry.estimatedSizeGB > 0
            ? "約\(entry.estimatedSizeGB.formatted())GBをダウンロードします。"
            : "モデルをダウンロードします。"
        let advice = manager.installationAdvice(for: entry)
        return "\(entry.displayName)を\(manager.selectedRuntime.rawValue)へインストールします。\(sizeMessage)\(advice)完了するまでMacをスリープさせないでください。"
    }

    private func isInstalled(_ entry: ModelCatalogEntry) -> Bool {
        guard !entry.matchingTokens.isEmpty else { return false }
        return manager.inventory.models.contains { model in
            let normalized = model.identifier.lowercased()
            return entry.matchingTokens.allSatisfy { normalized.contains($0.lowercased()) }
        }
    }
}
