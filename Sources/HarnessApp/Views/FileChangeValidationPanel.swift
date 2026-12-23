import Foundation
import HarnessCore
import SwiftUI

struct FileChangeValidationPanel: View {
    @Bindable var validation: ProjectValidationSession
    @Binding var isEnabled: Bool
    let isApplied: Bool
    let requiresFinalPlanValidation: Bool
    let onRetry: () -> Void
    let replanModel: ModelSelection?
    let replanInference: any ModelInferenceProvider
    let replanProject: @MainActor () -> HarnessProject?
    let onApplyReplan: (WorkPlanReplanProposal) -> Bool
    let reviewMode: CreationLoopReviewMode
    let onRequestExternalReview: (
        ProjectValidationReport,
        BuildFailureAnalysis?
    ) -> Void
    var onContinueRepair: ((BuildRepairPlan) -> Void)?

    @ViewBuilder
    var body: some View {
        if let status = validation.recoveryStatus { ValidationRecoveryNotice(status: status) }
        if isApplied, !validation.isRunning, !validation.canAutomaticallyStart, validation.report == nil {
            Button("状況を確認して再検証", action: onRetry)
        }
        if validation.isSupportKnown {
            if validation.isSupported {
                supportedContent
            } else {
                Text("保存後の自動検証はSwift PackageまたはXcodeプロジェクトに対応しています。").factoryCaption()
            }
        }
    }

    @ViewBuilder
    private var supportedContent: some View {
        if !isApplied {
            if requiresFinalPlanValidation {
                Text("計画途中では検証せず、全ファイル承認後にプロジェクト全体を必ず検証します。").factoryCaption()
            } else {
                Toggle(isOn: $isEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("保存後に自動検証").font(.harness(size: 12.5))
                        Text(validation.support?.automaticDescription ?? "対応する固定コマンドを実行します。").factoryCaption()
                    }
                }
            }
        } else if validation.isRunning {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    FactoryProgress(text: "変更後のプロジェクトを検証しています")
                    Text("完了するまでファイルの復元をロックします。").factoryCaption()
                }
                Spacer(minLength: 0)
                Button("停止") { validation.stop() }
            }
        } else if let report = validation.report {
            let assessment = report.succeeded ? nil : ValidationFailureClassifier.classify(
                report: report,
                analysis: validation.failureAnalysis
            )
            VStack(alignment: .leading, spacing: 10) {
                reportCard(report)
                if let assessment {
                    ValidationFailureClassificationView(assessment: assessment)
                }
                ValidationRevisionGuidanceView(
                    guidance: ValidationRevisionGuidanceBuilder.make(
                        report: report,
                        analysis: validation.failureAnalysis
                    ),
                    reviewMode: reviewMode,
                    onRequestExternalReview: {
                        onRequestExternalReview(
                            report,
                            validation.failureAnalysis
                        )
                    }
                )
                if assessment?.permitsCodeChanges == true, let onContinueRepair,
                   let plan = validation.failureAnalysis?.repairPlan, let first = plan.targets.first {
                    Button("このエラーで続けて直す（\(first.relativePath)）") { onContinueRepair(plan) }
                    .accessibilityIdentifier(HarnessAccessibilityID.fileChangeContinueRepair)
                }
                if assessment?.permitsCodeChanges == true {
                    WorkPlanReplanView(
                        model: replanModel,
                        inference: replanInference,
                        project: replanProject,
                        report: report,
                        analysis: validation.failureAnalysis,
                        onApply: onApplyReplan
                    )
                }
            }
        } else if let error = validation.errorMessage {
            HStack(alignment: .top, spacing: 18) {
                FactoryAttention(title: error, lines: ["変更は保持されています。再検証するか、下のボタンで元に戻せます。"], isFailure: true)
                Spacer(minLength: 0)
                Button("再検証", action: onRetry)
            }
        } else {
            Text("保存後の自動検証をスキップしました。").factoryCaption()
        }
    }

    @ViewBuilder private func reportCard(_ report: ProjectValidationReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                if report.succeeded {
                    Text("変更後の検証に合格しました").font(.harness(size: 12.5)).foregroundStyle(.white)
                } else {
                    FactoryAttention(title: "変更後の検証に失敗しました",
                                     lines: ["現在の変更は保持されています。下の「検証失敗を元に戻す」で安全に復元できます。"], isFailure: true)
                }
                Spacer(minLength: 0)
                if !report.succeeded { Button("再検証", action: onRetry) }
            }
            .padding(.bottom, 6)
            ForEach(report.checks.indices, id: \.self) { index in
                let check = report.checks[index]
                FactoryIndexLine(number: String(format: "%02d", index + 1), title: "\(check.kind.displayName)　\(duration(check.duration))",
                                 state: check.succeeded ? "合格" : "失敗", tone: check.succeeded ? .done : .normal)
            }
            if !report.succeeded, let output = failureOutput(report) {
                FactoryFold(title: "エラー出力") {
                    ScrollView {
                        Text(output)
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(FactoryDesign.link)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 100)
                }
                .padding(.top, 8)
            }
        }
    }

    private func duration(_ value: TimeInterval) -> String {
        String(format: "%.1f秒", value)
    }

    private func failureOutput(_ report: ProjectValidationReport) -> String? {
        guard let output = report.checks.first(where: { !$0.succeeded })?.output,
              !output.isEmpty else { return nil }
        return String(output.suffix(4_000))
    }
}
