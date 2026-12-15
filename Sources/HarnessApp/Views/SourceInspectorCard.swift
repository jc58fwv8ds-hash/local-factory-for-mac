import HarnessCore
import SwiftUI

struct SourceInspectorCard: View {
    let record: ProjectRecord
    let isInspecting: Bool
    let sourceChange: SourceChangeSummary?
    let onConnect: () -> Void
    let onCreateIPhoneApp: () -> Void
    let onInspect: () -> Void
    let onEdit: () -> Void
    let onValidate: () -> Void
    let onResumeValidation: () -> Void
    let onResumeFileEdit: () -> Void
    let onDiscardOperation: () -> Void
    let onResumeArtifactPlan: () -> Void
    let onDiscardArtifactPlan: () -> Void
    let onResumeRepair: () -> Void
    let onDiscardRepair: () -> Void
    let onSimulator: () -> Void
    let onPhysicalDevice: () -> Void
    let onShowCheckpoints: () -> Void
    let onDisconnect: () -> Void
    var onSetIcon: (() -> Void)?
    var onAddFramework: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                InspectorLabel(title: "SOURCE")
                Spacer()
                if record.sourceLocation == nil {
                    Text("未接続")
                        .font(.harness(.caption2, weight: .semibold))
                        .foregroundStyle(.orange)
                } else {
                    SourceHealthLabel(inspection: record.sourceInspection)
                }
            }

            if let sourceLocation = record.sourceLocation {
                connectedContent(sourceLocation: sourceLocation)
            } else {
                disconnectedContent
            }
        }
        .inspectorCard()
    }

    @ViewBuilder
    private func connectedContent(sourceLocation: String) -> some View {
        Text(sourceLocation)
            .font(.harness(.caption2).monospaced())
            .foregroundStyle(FactoryDesign.muted)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(sourceContextLimitLabel)

        if isInspecting {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("確認中…")
                    .font(.harness(.caption))
                    .foregroundStyle(.secondary)
            }
        } else if let inspection = record.sourceInspection {
            inspectionContent(inspection)
        } else {
            Text("未診断")
                .font(.harness(size: 12, weight: .light))
                .foregroundStyle(FactoryDesign.muted)
        }

        if let sourceChange {
            SourceChangeNotice(summary: sourceChange)
        }

        if let checkpoint = record.project.operationCheckpoint,
           checkpoint.operation == .projectValidation,
           record.project.repairResumeState == nil {
            ValidationResumeNotice(
                checkpoint: checkpoint,
                onResume: onResumeValidation,
                onDiscard: onDiscardOperation
            )
        }

        if let checkpoint = record.project.operationCheckpoint,
           checkpoint.operation == .fileEditInference {
            FileEditInferenceResumeNotice(
                checkpoint: checkpoint,
                onReopen: onResumeFileEdit,
                onDiscard: onDiscardOperation
            )
        }

        if let checkpoint = record.project.operationCheckpoint,
           checkpoint.operation == .artifactPlanning {
            ArtifactPlanningResumeNotice(
                checkpoint: checkpoint,
                onReopen: onResumeFileEdit,
                onDiscard: onDiscardOperation
            )
        }

        if let plan = record.project.artifactCreationPlan {
            ArtifactCreationPlanResumeNotice(
                plan: plan,
                onResume: onResumeArtifactPlan,
                onDiscard: onDiscardArtifactPlan
            )
        }

        if let repairResumeState = record.project.repairResumeState {
            RepairResumeNotice(
                state: repairResumeState,
                onResume: onResumeRepair,
                onDiscard: onDiscardRepair
            )
        }

        HStack(spacing: 20) {
            Button("ファイルを編集", action: onEdit)
                .buttonStyle(.plain)
                .font(.harness(size: 11.5, weight: .light)).tracking(1.4)
                .foregroundStyle(Color.white)
                .hoverGrainShake()
                .disabled(isInspecting)
                .accessibilityIdentifier(HarnessAccessibilityID.sourceEdit)
            if canValidate {
                Button("検証", action: onValidate)
                    .buttonStyle(.plain)
                    .font(.harness(size: 11.5, weight: .light)).tracking(1.4)
                    .foregroundStyle(FactoryDesign.dim)
                    .hoverGrainShake()
                    .disabled(isInspecting)
                    .accessibilityIdentifier(HarnessAccessibilityID.sourceValidate)
            }
            Spacer()
            Menu("その他") {
                if canUseSimulator {
                    Button("Simulatorを確認", action: onSimulator)
                    Button("実機iPhoneで確認", action: onPhysicalDevice)
                        .accessibilityIdentifier(HarnessAccessibilityID.physicalDeviceOpen)
                    if let onSetIcon {
                        Button("アイコンを設定…", action: onSetIcon)
                            .accessibilityIdentifier(HarnessAccessibilityID.sourceSetIcon)
                    }
                    if let onAddFramework {
                        Button("部品(xcframework)を加える…", action: onAddFramework)
                            .accessibilityIdentifier(HarnessAccessibilityID.sourceAddFramework)
                    }
                }
                if !record.project.fileCheckpoints.isEmpty {
                    Button("Git復元ポイント \(record.project.fileCheckpoints.count)", action: onShowCheckpoints)
                }
                Button(record.sourceInspection == nil ? "ソースを診断" : "再診断", action: onInspect)
                Divider()
                Button("接続解除", role: .destructive, action: onDisconnect)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .font(.harness(size: 11.5, weight: .light))
            .foregroundStyle(FactoryDesign.dim)
            .disabled(isInspecting)
        }
    }

    private var disconnectedContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button("フォルダを接続", action: onConnect)
                .buttonStyle(.plain)
                .font(.harness(size: 11.5, weight: .light)).tracking(1.4)
                .foregroundStyle(Color.white)
                .hoverGrainShake()
            Button("iPhoneアプリの土台を作る", action: onCreateIPhoneApp)
                .buttonStyle(.plain)
                .font(.harness(size: 11.5, weight: .light)).tracking(1.4)
                .foregroundStyle(FactoryDesign.dim)
                .hoverGrainShake()
                .accessibilityIdentifier(HarnessAccessibilityID.sourceCreateIPhoneApp)
        }
    }

    private var sourceContextLimitLabel: String {
        guard let model = record.project.selectedModel else {
            return "AIへの参照は読み取り専用・モデル選択後に上限決定"
        }
        let budget = SourceContextBudgetPolicy.budget(for: model)
        return "AI参照: 最大\(budget.maxFiles)ファイル・\(budget.maxTotalCharacters)文字"
    }

    private var canValidate: Bool {
        guard let inspection = record.sourceInspection else { return false }
        return inspection.manifestNames.contains {
            $0.lowercased() == "package.swift"
        } || inspection.technologies.contains(.xcode)
    }

    private var canUseSimulator: Bool {
        record.sourceInspection?.technologies.contains(.xcode) == true
    }

    @ViewBuilder
    private func inspectionContent(_ inspection: SourceInspection) -> some View {
        Text("\(inspection.fileCount)ファイル ／ \(inspection.sizeLabel)\(inspection.hasGitRepository ? " ／ Git" : "")")
            .font(.harness(size: 11.5, weight: .light).monospacedDigit())
            .foregroundStyle(FactoryDesign.muted)
            .help("最終確認: \(inspection.scannedAt.formatted())")
    }
}

private struct SourceHealthLabel: View {
    let inspection: SourceInspection?

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.harness(.caption2, weight: .semibold))
            .foregroundStyle(color)
    }

    private var title: String {
        switch inspection?.health {
        case .healthy: "確認済み"
        case .limited: "一部確認"
        case .missing: "見つかりません"
        case .unreadable: "読取不可"
        case nil: "未診断"
        }
    }

    private var symbol: String {
        switch inspection?.health {
        case .healthy: "checkmark.circle.fill"
        case .limited: "ellipsis.circle.fill"
        case .missing: "questionmark.folder.fill"
        case .unreadable: "exclamationmark.triangle.fill"
        case nil: "clock"
        }
    }

    private var color: Color {
        switch inspection?.health {
        case .healthy: .green
        case .limited: .orange
        case .missing, .unreadable: .red
        case nil: .secondary
        }
    }
}
