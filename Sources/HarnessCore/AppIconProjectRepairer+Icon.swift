import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension AppIconProjectRepairer {
    // MARK: - Icon material specification

    /// Rewrites `url` in place when its material breaks Apple's icon specification, returning
    /// whether it changed. A compliant icon, and one that cannot be decoded, are left exactly as
    /// they are.
    // Was `private`: called from ensureIconSet() in AppIconProjectRepairer.swift, which stayed there; widened
    // for that file-boundary crossing like transformedProjectText above.
    static func normalizeInPlace(_ url: URL) -> Bool {
        guard let normalized = normalizedIconPNG(from: url) else { return false }
        return (try? normalized.write(to: url, options: .atomic)) != nil
    }

    /// The normalized 1024×1024 opaque full-bleed PNG for the image at `url`, or nil when the
    /// image already complies (1024×1024, square, no transparent or semi-transparent pixel) or
    /// cannot be decoded.
    static func normalizedIconPNG(from url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let analysis = analyze(image) else { return nil }
        if image.width == 1024, image.height == 1024, analysis.minAlpha > 250,
           [.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo) {
            return nil
        }
        return fullBleedIconPNG(from: image, opaqueBounds: analysis.bounds)
    }

    /// Draws `image` as a 1024×1024 opaque full-bleed icon: any transparent border is cropped
    /// away first, the centre square is taken, and the corners are filled from an enlarged copy
    /// of the picture itself — never white, never a baked-in rounded corner; iOS masks the corners.
    static func fullBleedIconPNG(from image: CGImage) -> Data? {
        guard let analysis = analyze(image) else { return nil }
        return fullBleedIconPNG(from: image, opaqueBounds: analysis.bounds)
    }

    private static func fullBleedIconPNG(from image: CGImage, opaqueBounds: CGRect?) -> Data? {
        var picture = image
        if let bounds = opaqueBounds,
           bounds != CGRect(x: 0, y: 0, width: image.width, height: image.height),
           let cropped = image.cropping(to: bounds) {
            picture = cropped
        }
        let side = min(picture.width, picture.height)
        guard side > 0,
              let square = picture.cropping(to: CGRect(x: (picture.width - side) / 2,
                                                        y: (picture.height - side) / 2,
                                                        width: side, height: side)),
              let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        // Background pass, enlarged so any transparent rounded corner of the material is pushed
        // outside the canvas and the picture's own edge colours fill the corners.
        let backgroundSide = 1024.0 * 1.25
        let backgroundOrigin = (1024.0 - backgroundSide) / 2
        context.draw(square, in: CGRect(x: backgroundOrigin, y: backgroundOrigin,
                                        width: backgroundSide, height: backgroundSide))
        context.draw(square, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        guard let icon = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, icon, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// The least alpha in the image and the bounding box of its non-transparent pixels, in image
    /// coordinates (origin top-left). Analysis renders at most 2048px on a side; the box is
    /// scaled back, so a huge source costs no huge bitmap.
    private static func analyze(_ image: CGImage) -> (minAlpha: UInt8, bounds: CGRect?)? {
        let scale = min(1.0, 2048.0 / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var minAlpha: UInt8 = 255
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width * 4
            for x in 0..<width {
                let alpha = pixels[row + x * 4 + 3]
                if alpha < minAlpha { minAlpha = alpha }
                if alpha > 8 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= 0 else { return (minAlpha, nil) }
        let inverse = 1.0 / scale
        let bounds = CGRect(x: Double(minX) * inverse, y: Double(minY) * inverse,
                            width: Double(maxX - minX + 1) * inverse,
                            height: Double(maxY - minY + 1) * inverse)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (minAlpha, bounds.isNull ? nil : bounds)
    }

    static func declaredFilenames(in contentsURL: URL) -> [String] {
        guard let data = try? Data(contentsOf: contentsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let declared = json["images"] as? [[String: Any]] else { return [] }
        return declared.compactMap { $0["filename"] as? String }.filter { !$0.isEmpty }
    }

    static func iconSetContents(filename: String, platform: String) -> String {
        """
        {
          "images" : [
            {
              "filename" : "\(filename)",
              "idiom" : "universal",
              "platform" : "\(platform)",
              "size" : "1024x1024"
            }
          ],
          "info" : {
            "author" : "xcode",
            "version" : 1
          }
        }

        """
    }

    static func write(_ text: String, to url: URL) -> Bool {
        (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
    }
}
