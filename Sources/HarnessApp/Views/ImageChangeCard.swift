import AppKit
import AVKit
import HarnessCore
import SwiftUI

/// The card under an image request: progress, the finished picture (saved on this Mac), or why it failed.
struct ImageChangeCard: View {
    let change: ImageChange
    let stop: () -> Void

    var body: some View {
        FactoryEntry(label: change.isVideo ? "Film" : "Image", note: change.isRunning ? "作業中" : nil) {
            switch change.status {
            case .running(let step):
                JobProgress(step: step, kind: change.jobKind, startedAt: change.startedAt, output: change.output)
                FactoryLinks { Button("止める", action: stop) }
            case .stopped:
                Text("止めました。").factoryBody(dim: true)
            case .failed(let message):
                FactoryAttention(title: "生成できませんでした", lines: [message], isFailure: true)
            case .ready:
                EmptyView()
            }
            if let prompt = change.prompt, prompt != change.instruction {
                Text("プロンプト：\(prompt)").factoryCaption().lineLimit(2).help(prompt).padding(.top, 10)
            }
        }
    }
}

/// A running job, updated every second (2026-11-08, the user: show its progress). The script's own steps when it reports
/// them; else the time so far against the usual time, which stops short of the end and says so when the job runs longer;
/// else the time so far alone.
struct JobProgress: View {
    let step: String
    let kind: String?
    let startedAt: Date
    let output: URL?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = context.date.timeIntervalSince(startedAt)
            let expected = kind.flatMap { JobTimeEstimates().expected($0) }
            if let reported = output.flatMap(GenerationProgress.read(for:)) {
                FactoryProgress(share: reported.fraction,
                                text: "\(reported.label)(\(reported.step)/\(reported.of))・経過 \(JobTimeEstimates.duration(elapsed))")
            } else if let expected {
                FactoryProgress(share: min(elapsed / expected, 0.95),
                                text: step + "・" + (elapsed < expected ? "残り およそ \(JobTimeEstimates.duration(expected - elapsed))"
                                                    : "いつもより長くかかっています(経過 \(JobTimeEstimates.duration(elapsed)))"))
            } else {
                FactoryProgress(text: step + "・経過 \(JobTimeEstimates.duration(elapsed))")
            }
        }
    }
}

/// A finished picture or video inside the conversation, from the note's path, so it is there after the app restarts too.
struct GeneratedMediaView: View {
    let url: URL
    @State private var showsSteps = false

    private var steps: [URL] { GeneratedMedia.steps(of: url) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !GeneratedMedia.exists(url) {
                Text("ファイルが見つかりません: \(url.lastPathComponent)").factoryBody(dim: true)
            } else {
                if url.pathExtension == "mp4" {
                    VideoPreview(url: url).frame(height: 360).clipShape(Rectangle())
                } else if let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 420)
                        .clipShape(Rectangle())
                }
                if let recipe = WorkspaceStore.savedRecipe(for: url) {
                    Text("プロンプト：\(recipe.prompt)").factoryCaption().lineLimit(2).help(recipe.prompt)
                        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
                }
                FactoryLinks {
                    Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("開く") { NSWorkspace.shared.open(url) }
                    if !steps.isEmpty { Button(showsSteps ? "途中を閉じる" : "途中") { showsSteps.toggle() } }
                }
                if showsSteps { StepsRow(steps: steps) }
            }
        }
    }
}

/// The steps a picture went through, side by side, each with its name (1-着替え, 2-はだけ, …).
private struct StepsRow: View {
    let steps: [URL]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(steps, id: \.self) { step in
                    VStack(alignment: .leading, spacing: 4) {
                        Group {
                            if step.pathExtension == "mp4" {
                                VideoPreview(url: step).frame(width: 140, height: 200)
                            } else if let image = NSImage(contentsOf: step) {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 140, height: 200)
                            }
                        }
                        .clipShape(Rectangle())
                        .onTapGesture { NSWorkspace.shared.open(step) }
                        Text(step.deletingPathExtension().lastPathComponent).factoryCaption()
                    }
                }
            }
        }
    }
}

/// The player, from AppKit (2026-11-05): SwiftUI's VideoPlayer aborted the whole app the moment a finished video was shown
/// (getSuperclassMetadata inside _AVKit_SwiftUI on macOS 27.2).
struct VideoPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = AVPlayer(url: url)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause() }
}
