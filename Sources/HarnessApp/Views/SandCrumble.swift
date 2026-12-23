import AppKit
import SwiftUI

/// A pressed row or selected tile falls apart like sand (the mock's `shatter`): what is on the screen is cut into cells of
/// about 3pt that drop almost straight down, the lowest first, and the tile comes back after a second and a half.
struct SandCrumble: ViewModifier {
    let isEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGone = false
    @State private var anchor = SandAnchor()

    func body(content: Content) -> some View {
        content
            .opacity(isGone ? 0 : 1)
            .background { SandAnchorView(anchor: anchor) }
            .simultaneousGesture(TapGesture().onEnded {
                guard isEnabled, !reduceMotion, !isGone, anchor.crumble() else { return }
                isGone = true
                Task {
                    try? await Task.sleep(for: .milliseconds(1_500))
                    withAnimation(.easeOut(duration: 0.4)) { isGone = false }
                }
            })
    }
}

extension View {
    func sandCrumble(enabled: Bool = true) -> some View { modifier(SandCrumble(isEnabled: enabled)) }
}

private struct SandAnchorView: NSViewRepresentable {
    let anchor: SandAnchor
    func makeNSView(context: Context) -> NSView { PassThroughView() }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

private final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
private final class SandAnchor {
    weak var view: NSView?

    /// Copies the tile as it is now and lets the copy fall over the whole window. False when there is nothing to copy.
    func crumble() -> Bool {
        guard let view, let content = view.window?.contentView else { return false }
        // Views no longer clip by themselves, so the visible part can reach past the tile.
        let box = view.convert(view.visibleRect.intersection(view.bounds), to: content).integral.intersection(content.bounds)
        guard box.width > 8, box.height > 8, let copy = content.bitmapImageRepForCachingDisplay(in: box) else { return false }
        content.cacheDisplay(in: box, to: copy)
        guard let image = copy.cgImage else { return false }
        let sand = SandView(frame: content.bounds)
        sand.autoresizingMask = [.width, .height]
        content.addSubview(sand)
        sand.fall(image, from: content.isFlipped ? box : box.offsetBy(dx: 0, dy: content.bounds.height - box.maxY - box.minY))
        return true
    }
}

private final class SandView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fall(_ image: CGImage, from box: CGRect) {
        wantsLayer = true
        guard let layer else { return }
        var columns = min(90, max(10, Int((box.width / 3).rounded())))
        var rows = min(90, max(10, Int((box.height / 3).rounded())))
        if columns * rows > 2_400 {
            let shrink = (2_400 / Double(columns * rows)).squareRoot()
            columns = max(10, Int(Double(columns) * shrink))
            rows = max(10, Int(Double(rows) * shrink))
        }
        let cell = CGSize(width: box.width / CGFloat(columns), height: box.height / CGFloat(rows))
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        let timing = CAMediaTimingFunction(controlPoints: 0.45, 0.02, 0.85, 0.6)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for row in 0..<rows {
            for column in 0..<columns {
                let grain = CALayer()
                grain.contents = image
                grain.contentsRect = CGRect(x: CGFloat(column) / CGFloat(columns), y: CGFloat(row) / CGFloat(rows),
                                            width: 1 / CGFloat(columns), height: 1 / CGFloat(rows))
                grain.frame = CGRect(x: box.minX + CGFloat(column) * cell.width, y: box.minY + CGFloat(row) * cell.height,
                                     width: cell.width, height: cell.height)
                let start = grain.position
                let move = CABasicAnimation(keyPath: "position")
                move.toValue = NSValue(point: NSPoint(x: start.x + .random(in: -13...13), y: start.y + .random(in: 120...290)))
                let turn = CABasicAnimation(keyPath: "transform.rotation.z")
                turn.toValue = Double.random(in: -30...30) * .pi / 180
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.toValue = 0
                let all = CAAnimationGroup()
                all.animations = [move, turn, fade]
                all.duration = .random(in: 0.85...1.4)
                all.beginTime = now + Double(rows - row) * 0.0025 + .random(in: 0...0.03)
                all.timingFunction = timing
                all.fillMode = .both
                all.isRemovedOnCompletion = false
                grain.add(all, forKey: "fall")
                layer.addSublayer(grain)
            }
        }
        CATransaction.commit()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_900))
            self?.removeFromSuperview()
        }
    }
}
