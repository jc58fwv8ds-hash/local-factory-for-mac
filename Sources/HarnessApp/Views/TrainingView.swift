import AppKit
import AVFoundation
import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

/// 学習: the material for teaching a model something new (2026-11-08), reached from Film. The sets, named for what they
/// teach, then the chosen set's pictures and videos. Drop pictures, videos or whole folders anywhere on it, or pick them.
struct TrainingView: View {
    @State private var sets: [TrainingMaterials.Set] = []
    @State private var chosen: String?
    @State private var newName = ""
    @State private var isTargeted = false
    @State private var message: String?
    /// The face check (2026-11-10, the user: 「学習で入れた動画を音声はそのままで顔だけスワップできる様な機能」).
    @State private var swapVideo: URL?
    private var faceCheck: TrainingFaceCheck { .shared }

    private let materials = TrainingMaterials.standard

    private var current: TrainingMaterials.Set? { sets.first { $0.name == chosen } }

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Film — Training", title: "学習", sub: Text(counts)) {
                if current != nil { Button("ファイルを選ぶ", action: pick) }
            }
            HStack(spacing: 22) {
                ForEach(sets) { set in
                    Button(set.name) { chosen = set.name }.buttonStyle(.factoryMode(isSelected: set.name == chosen))
                        .accessibilityAddTraits(set.name == chosen ? .isSelected : [])
                        .contextMenu { Button("ゴミ箱に入れる", role: .destructive) { removeSet(set.name) } }
                }
                FactoryField(prompt: "覚えさせたいもの（例：浴衣）", text: $newName).onSubmit(addSet)
                Button("追加", action: addSet).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.vertical, 18)
            .factoryLine(.top, FactoryDesign.glassLineStrong)
            .factoryLine(.bottom, FactoryDesign.glassLineStrong)
            .padding(.top, 24)

            FactoryEntry(label: current.map { "Set — \($0.name)" } ?? "Set", isLast: true, note: current.map(note), spacing: 14) {
                if let current, !current.files.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], alignment: .leading, spacing: 18) {
                        ForEach(current.files, id: \.self) { file in
                            MaterialTile(file: file, swapFace: faceCheck.isRunning ? nil : { swapVideo = file }) { remove(file) }
                        }
                    }
                } else {
                    Text(current == nil ? "上で名前を付けて追加し、画像や動画、フォルダをここへ置いてください。"
                         : "画像や動画、フォルダをここへ置いてください。").factoryBody(dim: true)
                }
                if let message { Text(message).factoryCaption() }
                if faceCheck.isRunning, let video = faceCheck.video {
                    FactoryProgress(text: "「\(video.lastPathComponent)」の顔を入れ替えています" + (faceCheck.progress.map { "（\($0)）" } ?? ""))
                    FactoryLinks { Button("止める") { faceCheck.stop() } }
                } else if let result = faceCheck.result {
                    Text(result).factoryCaption()
                }
            }
        }
        .overlay { if isTargeted { Rectangle().strokeBorder(.white, lineWidth: 1) } }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: drop)
        .onAppear(perform: reload)
        .alert("顔だけ入れ替えて確かめる", isPresented: Binding(get: { swapVideo != nil }, set: { if !$0 { swapVideo = nil } }),
               presenting: swapVideo) { video in
            Button("顔の画像を選ぶ") { chooseFace(for: video) }
            Button("やめる", role: .cancel) {}
        } message: { video in
            Text("「\(video.lastPathComponent)」の顔を、選んだ画像の人物の顔に入れ替えた動画を作ります。声や音はそのままです。入れ替える顔は、あなたが作った CG の人物など、使ってよい顔に限ります。実在の人の顔は使えません。")
        }
    }

    private func chooseFace(for video: URL) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "入れ替える顔の画像(あなたが作った CG の人物)を選びます"
        guard panel.runModal() == .OK, let face = panel.url else { return }
        faceCheck.start(face: face, video: video) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    private var counts: String {
        "素材 \(sets.count) 組 ／ 画像 \(sets.reduce(0) { $0 + $1.pictures }) ／ 動画 \(sets.reduce(0) { $0 + $1.videos })"
    }

    private func note(_ set: TrainingMaterials.Set) -> String { "画像 \(set.pictures) ／ 動画 \(set.videos)" }

    private func reload() {
        sets = materials.sets()
        if chosen == nil || !sets.contains(where: { $0.name == chosen }) { chosen = sets.first?.name }
    }

    private func addSet() {
        guard let name = try? materials.addSet(named: newName) else { return }
        newName = ""
        reload()
        chosen = name
    }

    private func removeSet(_ name: String) {
        try? materials.removeSet(name)
        reload()
    }

    private func remove(_ file: URL) {
        try? materials.remove(file)
        reload()
    }

    private func add(_ urls: [URL]) {
        var target = chosen
        if target == nil { target = try? materials.addSet(named: urls.first?.deletingPathExtension().lastPathComponent ?? "") }
        guard let target else { return }
        let added = (try? materials.add(urls, to: target)) ?? 0
        message = added == 0 ? "画像か動画が見つかりませんでした。" : "\(added) 件を入れました。"
        reload()
        chosen = target
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .movie, .folder]
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let collected = URLBox()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { collected.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { add(collected.urls) }
        return true
    }
}

private final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var urls: [URL] = []
    func append(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
}

/// One picture or video: its picture (a video's first frame), its name, and × to put it in the Trash.
private struct MaterialTile: View {
    let file: URL
    /// For a video: makes a copy with the face swapped (nil while one is being made).
    var swapFace: (() -> Void)?
    let remove: () -> Void
    @State private var image: NSImage?

    private var isVideo: Bool { TrainingMaterials.videoTypes.contains(file.pathExtension.lowercased()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .overlay { if let image { Image(nsImage: image).resizable().scaledToFill() } else { FactoryDesign.emptyTile } }
                .frame(width: 120, height: 160).clipped()
                .overlay { Rectangle().strokeBorder(FactoryDesign.tileLine, lineWidth: 1) }
                .contentShape(Rectangle())
                .tileHover()
            Text(file.lastPathComponent).factoryCaption()
                .lineLimit(1).truncationMode(.middle).frame(width: 120, alignment: .leading)
            HStack(spacing: 12) {
                Button("削除", action: remove).help("ゴミ箱に入れる")
                if isVideo, let swapFace {
                    Button("顔を確かめる", action: swapFace)
                        .help("音はそのままで、顔だけ入れ替えた動画を作って確かめる")
                        .accessibilityIdentifier(HarnessAccessibilityID.trainingFaceSwap)
                }
            }
            .padding(.leading, -2)
        }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(file) }
        .contextMenu {
            if isVideo, let swapFace {
                Button("顔だけ入れ替えて確かめる…", action: swapFace)
            }
        }
        .task(id: file) { image = await Self.thumbnail(file) }
    }

    static func thumbnail(_ file: URL) async -> NSImage? {
        if TrainingMaterials.videoTypes.contains(file.pathExtension.lowercased()) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 240, height: 240)
            guard let frame = try? await generator.image(at: .zero).image else { return nil }
            return NSImage(cgImage: frame, size: .zero)
        }
        return NSImage(contentsOf: file)
    }
}
