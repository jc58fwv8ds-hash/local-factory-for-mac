import CoreGraphics
import Foundation
import ImageIO

/// Sets an iPhone app's icon from any picture (2026-11-10: the 14Translate icon came as a rounded square with black
/// corners, and the scaffold had no asset catalog). The material follows Apple's specification: a 1024×1024 square,
/// full-bleed, no transparency, no rounded corners or margin of its own — iOS applies the corner mask (2026-12-17:
/// flattening onto white left a white border and cut corners on the home screen). Any transparent border is cropped
/// away and the corners are filled from the picture itself, never white. See AppIconProjectRepairer.
public enum AppleAppIcon {
    public static let fileName = "AppIcon-1024.png"
    static let catalogContents = #"{"info":{"author":"xcode","version":1}}"# + "\n"

    static func iconSetContents(filename: String?) -> String {
        let file = filename.map { #""filename":"\#($0)","# } ?? ""
        return #"{"images":[{\#(file)"idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"# + "\n"
    }

    public enum Failure: LocalizedError, Equatable {
        case noIconSet, unreadable, unwritable
        public var errorDescription: String? {
            switch self {
            case .noIconSet: "アイコンの置き場所(Assets.xcassets/AppIcon.appiconset)が見つかりません。"
            case .unreadable: "画像を読み込めませんでした。"
            case .unwritable: "アイコンを書き出せませんでした。"
            }
        }
    }

    /// The AppIcon set inside the project, made in the app's folder when the project has an asset catalog without one.
    public static func iconSet(in root: URL) throws -> URL {
        let fileManager = FileManager.default
        let entries = fileManager.enumerator(at: root, includingPropertiesForKeys: nil,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let url = entries?.nextObject() as? URL {
            if url.lastPathComponent == "AppIcon.appiconset" { return url }
            if url.pathComponents.contains(where: { $0.hasSuffix(".xcodeproj") || $0 == "build" || $0 == "DerivedData" }) {
                entries?.skipDescendants()
            }
        }
        throw Failure.noIconSet
    }

    /// Writes the icon and returns where it went.
    @discardableResult
    public static func install(picture: URL, projectRoot: URL) throws -> URL {
        let set = try iconSet(in: projectRoot)
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        guard let icon = AppIconProjectRepairer.fullBleedIconPNG(from: image) else { throw Failure.unreadable }
        let output = set.appendingPathComponent(fileName)
        do {
            try icon.write(to: output, options: .atomic)
        } catch {
            throw Failure.unwritable
        }
        try iconSetContents(filename: fileName).write(to: set.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
        return output
    }
}
