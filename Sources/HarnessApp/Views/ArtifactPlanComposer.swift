import HarnessCore
import SwiftUI

struct ArtifactPlanComposer: View {
    @Bindable var planner: ArtifactPlanSession
    let existingPaths: [String]
    let onStart: (ArtifactCreationPlan) -> Void
    /// Starts the plan with 「おまかせ」 (2026-11-10); set before the plan exists, it starts as soon as the plan is made.
    var onStartAutopilot: ((ArtifactCreationPlan) -> Void)?
    @Binding var autopilotRequested: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FactoryEntry(label: "Plan — 複数ファイルの成果物計画", isLast: true, spacing: 14) {
                    Text("ローカルAIが目的を2〜8件の新規ファイルへ分解します。内容は1件ずつ差分確認し、一括保存しません。").factoryBody(dim: true)
                    FactoryFormField(label: "作りたいもの", prompt: "例：設定を読み込んで検証する小さなSwift機能を追加して",
                                     text: $planner.instruction, lineLimit: 2...5)
                        .disabled(planner.isGenerating)
                    HStack(spacing: 18) {
                        if planner.isGenerating {
                            FactoryProgress(text: "計画を作っています")
                            Button("停止") { planner.stop() }
                        } else {
                            Button("計画だけ作る") { planner.generate(existingPaths: existingPaths) }
                                .disabled(!planner.canGenerate)
                            if onStartAutopilot != nil { autopilotButton }
                        }
                    }
                    if let error = planner.errorMessage {
                        FactoryAttention(title: "計画を作れませんでした", lines: [error], isFailure: true)
                    }
                }
                if let plan = planner.plan { planPreview(plan) }
            }
            .padding(.horizontal, 30)
        }
        .onChange(of: planner.plan) { _, plan in
            if autopilotRequested, let plan, let onStartAutopilot {
                autopilotRequested = false
                onStartAutopilot(plan)
            }
        }
        .onChange(of: planner.isGenerating) { _, generating in
            if !generating && planner.plan == nil { autopilotRequested = false }
        }
    }

    private var autopilotButton: some View {
        Button("おまかせで作る →") {
            autopilotRequested = true
            planner.generate(existingPaths: existingPaths)
        }
        .buttonStyle(.factoryMain)
        .disabled(!planner.canGenerate)
        .help("必要なファイルを考えて、1つずつ作り、ビルドとテストで確かめ、失敗したら直すまでを自動で進めます。")
        .accessibilityIdentifier(HarnessAccessibilityID.artifactPlanAutopilot)
    }

    private func planPreview(_ plan: ArtifactCreationPlan) -> some View {
        FactoryEntry(label: "Targets — 作るファイル", isLast: true, note: "\(plan.targets.count) ファイル") {
            ForEach(Array(plan.targets.enumerated()), id: \.element.id) { index, target in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(String(format: "%02d", index + 1)).font(.harness(size: 10)).tracking(2)
                            .foregroundStyle(FactoryDesign.muted).frame(width: 44, alignment: .leading)
                        Text(target.relativePath).font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                    }
                    Text(target.instruction).factoryCaption().lineLimit(3).padding(.leading, 44)
                }
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .factoryLine(.bottom)
            }
            HStack(spacing: 18) {
                Button("1ファイルずつ確かめながら進める") { onStart(plan) }
                if let onStartAutopilot {
                    Button("この計画をおまかせで作る →") { onStartAutopilot(plan) }.buttonStyle(.factoryMain)
                }
            }
            .padding(.top, 18)
        }
    }
}
