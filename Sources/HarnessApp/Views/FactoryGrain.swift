import AppKit
import SwiftUI

/// Film grain, moved by Core Animation: one noise tile drawn once and shifted in steps. Nothing is redrawn on the main
/// thread, so it neither stutters while a reply streams in nor costs the app anything.
struct FactoryGrain: NSViewRepresentable {
    enum Kind {
        case stage // the glass: hardly visible, always there
        case row   // the white menu and index rows, under the pointer
        case tile  // pictures, under the pointer
    }

    let kind: Kind

    func makeNSView(context: Context) -> GrainView { GrainView(kind: kind) }
    func updateNSView(_ view: GrainView, context: Context) {}
}

final class GrainView: NSView {
    private let columns = CAReplicatorLayer()
    private let rows = CAReplicatorLayer()
    private let tile = CALayer()
    private let kind: FactoryGrain.Kind
    private static let side: CGFloat = 300
    /// The tile travels up to 50pt either way.
    private static let margin: CGFloat = 60

    init(kind: FactoryGrain.Kind) {
        self.kind = kind
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        tile.contents = GrainNoise.image(for: kind)
        tile.frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        columns.addSublayer(tile)
        columns.instanceTransform = CATransform3DMakeTranslation(Self.side, 0, 0)
        rows.addSublayer(columns)
        rows.instanceTransform = CATransform3DMakeTranslation(0, Self.side, 0)
        layer?.addSublayer(rows)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rows.position = CGPoint(x: -Self.margin, y: -Self.margin)
        columns.instanceCount = Int(((bounds.width + Self.margin * 2) / Self.side).rounded(.up))
        rows.instanceCount = Int(((bounds.height + Self.margin * 2) / Self.side).rounded(.up))
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, rows.animation(forKey: "grain") == nil,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        rows.add(motion, forKey: "grain")
    }

    /// `@keyframes grain`: five positions, each reached in the given number of steps.
    private var motion: CAAnimation {
        let (duration, steps): (Double, Int) = switch kind {
        case .stage: (1.4, 6)
        case .row: (0.5, 4)
        case .tile: (0.45, 4)
        }
        let stops: [(CGFloat, CGFloat)] = [(0, 0), (-40, 30), (30, -50), (-50, -20), (40, 40), (0, 0)]
        var values: [NSValue] = []
        for (from, to) in zip(stops, stops.dropFirst()) {
            for step in 0..<steps {
                let part = CGFloat(step) / CGFloat(steps)
                values.append(NSValue(size: NSSize(width: from.0 + (to.0 - from.0) * part, height: from.1 + (to.1 - from.1) * part)))
            }
        }
        let animation = CAKeyframeAnimation(keyPath: "transform.translation")
        animation.values = values
        animation.calculationMode = .discrete
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }
}

/// The noise tiles. On white rows the mock multiplies grey noise, which is the same as black at the matching opacity; on
/// pictures it overlays it, which darkens and lightens, so black and white grains stand for the two halves.
@MainActor
private enum GrainNoise {
    private static var made: [FactoryGrain.Kind: CGImage] = [:]

    static func image(for kind: FactoryGrain.Kind) -> CGImage? {
        if let image = made[kind] { return image }
        let side = 300
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }
        /// About normal, mean 0.5: the sum of two octaves of noise looks like this.
        func noise() -> Double { (next() + next() + next() + next()) / 4 }
        for index in 0..<(side * side) {
            let grey = noise(), cover = noise() * 0.6
            let (white, alpha): (Bool, Double) = switch kind {
            case .stage: (grey > 0.5, cover * 0.05 * abs(grey - 0.5) * 4)
            case .row: (false, cover * 0.18 * (1 - grey) * 2)
            case .tile: (grey > 0.5, cover * 0.5 * abs(grey - 0.5) * 4)
            }
            let value = UInt8((alpha * 255).rounded())
            let at = index * 4
            if white { pixels[at] = value; pixels[at + 1] = value; pixels[at + 2] = value }
            pixels[at + 3] = value
        }
        let image = CGDataProvider(data: Data(pixels) as CFData).flatMap {
            CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
        made[kind] = image
        return image
    }
}
