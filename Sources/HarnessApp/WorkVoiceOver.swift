import AVFoundation
import Foundation
import HarnessCore
import Observation

/// 完成した動画に、あとから声を付ける(2026-12-24、GUI parity G1。ユーザー判断:「動画への音声付けは新しい派生ワーク
/// として小さく実装、音声の有無の判定は保存項目を増やさずファイルの実際の音声トラック確認で済ませる」)。
/// 学習の `TrainingFaceCheck` とは違い、結果はファイルを返すだけでなく、会話に書き足して `WorksModel.attachVoiced`
/// で派生 work として残す(「動画にする」「指示する」と同じ見え方で一覧に出る)。
@MainActor @Observable
final class WorkVoiceOver {
    static let shared = WorkVoiceOver()

    /// The video being worked on, while a run is going.
    private(set) var video: URL?
    /// What the last run ended with.
    private(set) var result: String?
    /// What `video` was for the run `result` belongs to (`video` clears once a run ends; a caller showing its own
    /// result beside its own work, like `WorkActions`, needs this to still match it).
    private(set) var lastVoiced: URL?
    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    static func hasAudioTrack(_ file: URL) async -> Bool {
        !((try? await AVURLAsset(url: file).loadTracks(withMediaType: .audio)) ?? []).isEmpty
    }

    /// Starts unless one is running already, or the catalog has no voice command, or the video already has one.
    func start(text: String, work: Work, store: WorkspaceStore, works: WorksModel) {
        guard task == nil, let file = work.file, let command = store.purposeSettings.catalog.voiceCommand else { return }
        video = file
        lastVoiced = file
        result = nil
        task = Task {
            defer { task = nil; video = nil }
            if await Self.hasAudioTrack(file) {
                result = "この動画にはもう音声があります。"
                return
            }
            let askID = UUID()
            let output = WorkspaceStore.imageFolder.appendingPathComponent("\(askID.uuidString.prefix(8))-声付け.mp4")
            let caption = "吐息まじりの、近い距離感の大人の女性の声"
            let made = await store.runVoice(command, ["{video}": file.path, "{text}": text, "{caption}": caption,
                                                       "{output}": output.path, "{seed}": String(Int.random(in: 0..<1_000_000))])
            guard made, FileManager.default.fileExists(atPath: output.path) else {
                try? FileManager.default.removeItem(at: output)
                result = "声を付けられませんでした。"
                return
            }
            if works.attachVoiced(output, askID: askID, text: text, derivedFrom: work, in: store) {
                result = "できました: \(output.lastPathComponent)"
            } else {
                try? FileManager.default.removeItem(at: output)
                result = "声は付けられましたが、一覧に記録できませんでした。"
            }
        }
    }
}
