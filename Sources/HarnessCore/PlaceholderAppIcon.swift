import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A deterministic placeholder icon for a freshly scaffolded app (2026-12-17).
///
/// The install guard refuses an app whose icon set is empty, so a scaffold
/// that ships no image produces an app the Factory itself will not install —
/// "make me an app" could never reach the phone. The scaffold therefore
/// carries this generated 1024×1024 full-bleed icon (product initial on a
/// colour derived from the product name) until the user replaces it through
/// 「アイコンを設定」. It is a placeholder, not artwork: no model call, no
/// randomness, same product name always yields the same bytes.
public enum PlaceholderAppIcon {
    public static func pngData(productName: String) -> Data? {
        let size = 1024
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        let hue = Double(stableHash(productName) % 360) / 360.0
        let top = hsv(hue: hue, saturation: 0.55, value: 0.85)
        let bottom = hsv(hue: hue, saturation: 0.75, value: 0.55)
        let colors = [top, bottom] as CFArray
        if let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(size)),
                end: CGPoint(x: 0, y: 0),
                options: []
            )
        } else {
            context.setFillColor(bottom)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }

        let initial = String(productName.prefix(1)).uppercased()
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 560, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(red: 1, green: 1, blue: 1, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: initial, attributes: attributes)
        )
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        context.textPosition = CGPoint(
            x: (CGFloat(size) - bounds.width) / 2 - bounds.minX,
            y: (CGFloat(size) - bounds.height) / 2 - bounds.minY
        )
        CTLineDraw(line, context)

        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// FNV-1a over the UTF-8 bytes: stable across runs and processes,
    /// unlike `Hasher`, which is seeded per process.
    private static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    private static func hsv(hue: Double, saturation: Double, value: Double) -> CGColor {
        let sector = Int(hue * 6) % 6
        let fraction = hue * 6 - Double(Int(hue * 6))
        let p = value * (1 - saturation)
        let q = value * (1 - saturation * fraction)
        let t = value * (1 - saturation * (1 - fraction))
        let (red, green, blue): (Double, Double, Double) = switch sector {
        case 0: (value, t, p)
        case 1: (q, value, p)
        case 2: (p, value, t)
        case 3: (p, q, value)
        case 4: (t, p, value)
        default: (value, p, q)
        }
        return CGColor(red: red, green: green, blue: blue, alpha: 1)
    }
}
