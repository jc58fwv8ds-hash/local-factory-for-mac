import HarnessCore
import SwiftUI

struct ProjectValidationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: ProjectValidationSession
    let model: ModelSelection?
    let inference: any ModelInferenceProvider
    let project: @MainActor () -> HarnessProject?
    let onApplyReplan: (WorkPlanReplanProposal) -> Bool
    let onStart: @MainActor () -> Void
    let onComplete: @MainActor @Sendable (ProjectValidationReport) -> Void
    let onRequestRepair: (BuildRepairPlan, BuildRepairTarget) -> Void
    let reviewMode: CreationLoopReviewMode
    let onRequestExternalReview: (
        ProjectValidationReport,
        BuildFailureAnalysis?
    ) -> Void
    let startsAutomatically: Bool
    @State private var didRequestAutomaticStart = false

    init(
        rootPath: String,
        provider: any ProjectValidating,
        model: ModelSelection?,
        inference: any ModelInferenceProvider,
        project: @escaping @MainActor () -> HarnessProject?,
        onApplyReplan: @escaping (WorkPlanReplanProposal) -> Bool,
        startsAutomatically: Bool = false,
        onStart: @escaping @MainActor () -> Void,
        onComplete: @escaping @MainActor @Sendable (ProjectValidationReport) -> Void,
        onRequestRepair: @escaping (BuildRepairPlan, BuildRepairTarget) -> Void,
        reviewMode: CreationLoopReviewMode,
        onRequestExternalReview: @escaping (
            ProjectValidationReport,
            BuildFailureAnalysis?
        ) -> Void
    ) {
        _session = State(
            initialValue: ProjectValidationSession(
                rootPath: rootPath,
                provider: provider
            )
        )
        self.model = model
        self.inference = inference
        self.project = project
        self.onApplyReplan = onApplyReplan
        self.onStart = onStart
        self.onComplete = onComplete
        self.onRequestRepair = onRequestRepair
        self.reviewMode = reviewMode
        self.onRequestExternalReview = onRequestExternalReview
        self.startsAutomatically = startsAutomatically
    }

    var body: some View {
        FactorySheet(eyebrow: "Validation", title: "プロジェクト検証",
                     sub: session.support?.headerDescription ?? "検証方式を確認しています", onClose: { dismiss() }) {
            FactoryEntry(label: "Command — 実行するコマンド", spacing: 10) {
                Text(session.support?.commandSummary ?? "確認中")
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    .textSelection(.enabled)
                if let containerName = session.support?.containerName {
                    Text(containerName).font(.system(size: 11, design: .monospaced)).foregroundStyle(FactoryDesign.caption)
                }
                Text("任意のシェルコマンドや公開・署名処理は実行しません。各処理は3分で停止します。").factoryCaption()
            }
            if let status = session.recoveryStatus { ValidationRecoveryNotice(status: status) }
            content
        } footer: {
            Text(session.rootPath)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(FactoryDesign.caption)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Button(session.isRunning ? "停止" : session.support?.startButtonTitle ?? "確認中") {
                if session.isRunning { session.stop() } else { startValidation() }
            }
            .buttonStyle(.factoryBox)
            .disabled(!session.isRunning && !session.isSupported)
            .accessibilityIdentifier(HarnessAccessibilityID.projectValidationRun)
        }
        .frame(minWidth: 760, minHeight: 600)
        .task {
            if !session.isSupportKnown {
                await session.detectSupport()
            }
            if startsAutomatically,
               !didRequestAutomaticStart,
                session.isSupported, session.canAutomaticallyStart {
                didRequestAutomaticStart = true
                session.startAutomatically(onStart: onStart, onComplete: onComplete)
            }
        }
        .onDisappear { session.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if session.isRunning {
            FactoryEntry(label: "Running — 検証中", spacing: 10) {
                FactoryProgress(text: session.support?.system == .xcode
                    ? "Xcodeのビルドとテストを実行しています" : "ビルドを実行しています")
                Text("依存関係の解決には時間がかかる場合があります。").factoryCaption()
            }
        } else if let report = session.report {
            let assessment = report.succeeded ? nil : ValidationFailureClassifier.classify(
                report: report,
                analysis: session.failureAnalysis
            )
            VStack(alignment: .leading, spacing: 0) {
                FactoryEntry(label: "Result — 検証結果") {
                    Text(report.succeeded ? "すべての検証に合格しました。" : "検証結果を確認してください。")
                        .factoryBody().padding(.bottom, 6)
                    ForEach(report.checks.indices, id: \.self) { index in
                        ValidationCheckLine(number: index + 1, check: report.checks[index])
                    }
                }

                if let assessment {
                    ValidationFailureClassificationView(assessment: assessment)
                }

                if assessment?.permitsCodeChanges == true,
                   let analysis = session.failureAnalysis {
                    ValidationFailureAnalysisView(
                        analysis: analysis,
                        onRequestRepair: requestRepair
                    )
                }

                ValidationRevisionGuidanceView(
                    guidance: ValidationRevisionGuidanceBuilder.make(
                        report: report,
                        analysis: session.failureAnalysis
                    ),
                    reviewMode: reviewMode,
                    onRequestExternalReview: {
                        dismiss()
                        onRequestExternalReview(report, session.failureAnalysis)
                    }
                )

                if assessment?.permitsCodeChanges == true {
                    WorkPlanReplanView(
                        model: model,
                        inference: inference,
                        project: project,
                        report: report,
                        analysis: session.failureAnalysis,
                        onApply: onApplyReplan
                    )
                }
            }
        } else if session.isSupportKnown && !session.isSupported {
            FactoryEntry(label: "Not found — 検証対象を確認できません") {
                Text("Package.swiftまたはXcodeプロジェクトを確認してください。").factoryBody()
            }
        } else {
            FactoryEntry(label: "Ready — 検証を開始できます") {
                Text(session.support?.idleDescription ?? "検証方式を確認しています。").factoryBody()
            }
        }

        if let errorMessage = session.errorMessage {
            FactoryAttention(title: "検証を進められませんでした", lines: [errorMessage], isFailure: true)
        }
    }

    private func requestRepair(
        _ plan: BuildRepairPlan,
        _ target: BuildRepairTarget
    ) {
        dismiss()
        onRequestRepair(plan, target)
    }

    private func startValidation() {
        onStart()
        session.start(onComplete: onComplete)
    }
}

/// One check of the validation. A failed one shows its output at once; that of a passed one stays folded.
private struct ValidationCheckLine: View {
    let number: Int
    let check: ProjectValidationCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FactoryIndexLine(number: String(format: "%02d", number),
                             title: "\(check.kind.displayName)　" + String(format: "%.1f秒", check.duration) + "　終了コード \(check.exitCode)",
                             state: check.succeeded ? "合格" : "失敗", tone: check.succeeded ? .done : .normal)
            if check.succeeded {
                FactoryFold(title: "出力") { output }
            } else {
                output
            }
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder private var output: some View {
        ScrollView([.horizontal, .vertical]) {
            Text(check.output.isEmpty ? "出力はありません" : check.output)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(FactoryDesign.link)
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        }
        .defaultScrollAnchor(.bottomLeading)
        .frame(minHeight: 90, maxHeight: 180)
        .padding(9)
        .overlay(Rectangle().stroke(FactoryDesign.glassLine))
        if check.outputWasTruncated {
            Text("長い出力の末尾40KBを表示しています。").factoryCaption()
        }
    }
}
