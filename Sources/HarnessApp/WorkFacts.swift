import AppKit
import AVFoundation
import ImageIO
import Observation

/// Size, length and a small picture of a finished file, read once off the main thread when its tile first appears.
@MainActor
@Observable
final class WorkFacts {
    struct Facts {
        var size: CGSize?
        var seconds: Double?
        var hasAudio: Bool?
        var thumbnail: NSImage?
    }

    private var known: [URL: Facts] = [:]
    @ObservationIgnored private var asked = Set<URL>()

    func facts(for file: URL?) -> Facts? { file.flatMap { known[$0] } }

    func load(_ file: URL?) async {
        guard let file, asked.insert(file).inserted else { return }
        known[file] = file.pathExtension == "mp4" ? await Self.video(file) : await Self.picture(file)
    }

    /// After a file was put back or replaced at the same path.
    func forget(_ file: URL) {
        asked.remove(file)
        known[file] = nil
    }

    nonisolated private static func picture(_ file: URL) async -> Facts {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return Facts() }
        let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var size: CGSize?
        if let width = details?[kCGImagePropertyPixelWidth] as? Int, let height = details?[kCGImagePropertyPixelHeight] as? Int {
            size = CGSize(width: width, height: height)
        }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 520,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        return Facts(size: size, thumbnail: small.map { NSImage(cgImage: $0, size: .zero) })
    }

    nonisolated private static func video(_ file: URL) async -> Facts {
        let asset = AVURLAsset(url: file)
        let track = try? await asset.loadTracks(withMediaType: .video).first
        let size = try? await track?.load(.naturalSize)
        let seconds = try? await asset.load(.duration).seconds
        let sounds = try? await asset.loadTracks(withMediaType: .audio)
        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 520, height: 520)
        let frame = try? await maker.image(at: .zero).image
        return Facts(size: size, seconds: seconds, hasAudio: sounds.map { !$0.isEmpty }, thumbnail: frame.map { NSImage(cgImage: $0, size: .zero) })
    }
}

extension WorkFacts.Facts {
    var sizeText: String? { size.map { "\(Int($0.width)) × \(Int($0.height))" } }
    var secondsText: String? { seconds.map { "\(max(1, Int($0.rounded()))) 秒" } }
    var audioText: String? { hasAudio.map { $0 ? "音声あり" : "音声なし" } }
}
