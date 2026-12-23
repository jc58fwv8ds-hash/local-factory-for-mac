import HarnessCore
import SwiftUI

struct VoiceEngineBenchmarkCard: View {
    @Bindable var engineStore: VoiceEngineStore
    let capsules: [VoiceCapsuleManifest]

    @State private var selectedCapsuleID: UUID?

    private var session: VoiceEngineBenchmarkSession {
        engineStore.benchmarkSession
    }

    private var eligibleCapsules: [VoiceCapsuleManifest] {
        capsules.filter { $0.references.first?.transcriptContentHash != nil }
    }

    var body: some View {
        FactoryEntry(label: "Speed — 実音声チェック", isLast: true, spacing: 10) {
            Text("同じ短文を2回生成し、待ち時間と実時間比をこのMacで測ります。実時間比は1より小さいほど高速です。文章と音声は保存しません。").factoryBody(dim: true)
            capsuleSelection
            if engineStore.isBenchmarking {
                FactoryProgress(share: Double(session.currentStep - 1) / Double(VoiceEngineBenchmarkPolicy.requiredMeasurementCount),
                                text: "\(session.currentStep)回目を生成しています。初回はモデルの準備を含むため長くなることがあります。")
            } else if !engineStore.readiness.canSynthesize {
                Text("ローカル音声エンジンの導入と診断が終わると測定できます。").factoryCaption()
            }
            if let report = session.report { reportView(report) }
            if let message = session.cancellationMessage { Text(message).factoryCaption() }
            if let error = session.errorMessage {
                FactoryAttention(title: "測定できませんでした", lines: [error], isFailure: true)
            }
            FactoryLinks { controls }
        }
        .onAppear { resolveSelection() }
        .onChange(of: eligibleCapsules.map(\.id)) { _, _ in resolveSelection() }
        .onDisappear { engineStore.stopBenchmark() }
    }

    @ViewBuilder
    private var controls: some View {
        if engineStore.isBenchmarking {
            Button("中止") { engineStore.stopBenchmark() }
                .accessibilityIdentifier(HarnessAccessibilityID.voiceEngineBenchmarkStop)
        } else {
            Button("性能を測る") {
                guard let selectedCapsuleID else { return }
                engineStore.startBenchmark(capsuleID: selectedCapsuleID)
            }
            .disabled(
                !engineStore.readiness.canSynthesize
                    || engineStore.isRefreshing
                    || engineStore.isInstalling
                    || selectedCapsuleID == nil
            )
            .accessibilityIdentifier(HarnessAccessibilityID.voiceEngineBenchmarkRun)
        }
    }

    @ViewBuilder
    private var capsuleSelection: some View {
        if eligibleCapsules.count > 1 {
            FactoryChoice(label: "テストする声", options: eligibleCapsules.map { (Optional($0.id), $0.displayName) }, selection: $selectedCapsuleID)
        } else {
            Text(eligibleCapsules.first.map { "テストする声　\($0.displayName)" } ?? "文字起こし付きの声モデルを先に用意してください").factoryCaption()
        }
    }

    private func reportView(_ report: VoiceEngineBenchmarkReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryAttention(title: assessmentTitle(report.assessment), lines: [assessmentDetail(report.assessment)])
                .padding(.bottom, 10)
            FactoryValueLine(name: "初回", value: text(report.initialMeasurement))
            FactoryValueLine(name: "再測定", value: text(report.repeatedMeasurement))
        }
    }

    private func text(_ measurement: VoiceEngineBenchmarkMeasurement?) -> String {
        measurement.map {
            String(format: "%.2f秒 ／ 実時間比 %.2f", Double($0.elapsedMilliseconds) / 1_000, $0.realTimeFactor)
        } ?? "—"
    }

    private func assessmentTitle(_ assessment: VoiceEngineBenchmarkAssessment) -> String {
        switch assessment {
        case .conversationCandidate: "会話への接続候補"
        case .usableWithPause: "少し間を置けば利用可能"
        case .previewOnly: "現在は試聴向け"
        }
    }

    private func assessmentDetail(_ assessment: VoiceEngineBenchmarkAssessment) -> String {
        switch assessment {
        case .conversationCandidate:
            "速度の一次基準を通過しました。次は実際に聞いて、日本語の自然さと声の近さを確認します。"
        case .usableWithPause:
            "音声は生成できますが、会話では待ち時間を感じる可能性があります。標準音声への自動切替を維持します。"
        case .previewOnly:
            "今の非ストリーミング経路では会話の間が長くなります。モデル常駐化かストリーミング化が必要です。"
        }
    }

    private func resolveSelection() {
        if let selectedCapsuleID,
           eligibleCapsules.contains(where: { $0.id == selectedCapsuleID }) {
            return
        }
        selectedCapsuleID = eligibleCapsules.first?.id
    }
}
