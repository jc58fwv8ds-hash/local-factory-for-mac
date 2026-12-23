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
        InspectorSection(title: "Source", state: record.sourceLocation == nil ? "未接続" : health) {
            if let sourceLocation = record.sourceLocation {
                connectedContent(sourceLocation: sourceLocation)
            } else {
                FactoryLinks {
                    Button("フォルダを接続", action: onConnect).buttonStyle(.factoryLink(.white))
                    Button("iPhoneアプリの土台を作る", action: onCreateIPhoneApp)
                        .accessibilityIdentifier(HarnessAccessibilityID.sourceCreateIPhoneApp)
                }
            }
        }
    }

    @ViewBuilder
    private func connectedContent(sourceLocation: String) -> some View {
        Text(sourceLocation).factoryCaption().lineLimit(1).truncationMode(.middle).help(sourceContextLimitLabel)
        if isInspecting {
            FactoryProgress(text: "確認しています")
        } else if let inspection = record.sourceInspection {
            Text("\(inspection.fileCount)ファイル ／ \(inspection.sizeLabel)\(inspection.hasGitRepository ? " ／ Git" : "")")
                .factoryCaption().monospacedDigit()
                .help("最終確認: \(inspection.scannedAt.formatted())")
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

        HStack(spacing: 18) {
            Button("ファイルを編集", action: onEdit).buttonStyle(.factoryLink(.white))
                .accessibilityIdentifier(HarnessAccessibilityID.sourceEdit)
            if canValidate {
                Button("検証", action: onValidate).accessibilityIdentifier(HarnessAccessibilityID.sourceValidate)
            }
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
            .menuStyle(.button).buttonStyle(.factoryLink).menuIndicator(.hidden).fixedSize()
        }
        .padding(.leading, -2).padding(.top, 6)
        .disabled(isInspecting)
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

    private var health: String {
        switch record.sourceInspection?.health {
        case .healthy: "確認済み"
        case .limited: "一部確認"
        case .missing: "見つかりません"
        case .unreadable: "読取不可"
        case nil: "未診断"
        }
    }
}
