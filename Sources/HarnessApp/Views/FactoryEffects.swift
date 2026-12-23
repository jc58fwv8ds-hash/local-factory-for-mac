import SwiftUI

/// What the mock does under the pointer: rows and tiles get moving grain and one short shake as the pointer enters;
/// links and buttons only shake once when pressed.
struct HoverGrain: ViewModifier {
    let kind: FactoryGrain.Kind
    let shakes: Bool
    @State private var isHovering = false
    @State private var entries = 0

    func body(content: Content) -> some View {
        content
            .overlay { if isHovering { FactoryGrain(kind: kind).allowsHitTesting(false) } }
            .modifier(Burst(count: entries))
            .onHover { now in
                isHovering = now
                if now && shakes { entries += 1 }
            }
    }
}

private struct PressBurst: ViewModifier {
    let isPressed: Bool
    @State private var presses = 0

    func body(content: Content) -> some View {
        content
            .modifier(Burst(count: presses))
            .onChange(of: isPressed) { _, now in if now { presses += 1 } }
    }
}

/// `@keyframes burst`: 0.18 seconds, 1.5pt one way and the other, then still. The view itself stays the same view; only
/// its offset is animated.
private struct Burst: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let count: Int
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(BurstOffset(progress: progress))
            .onChange(of: count) { _, _ in
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.18)) { progress += 1 }
            }
    }
}

private struct BurstOffset: GeometryEffect {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let stops: [(at: CGFloat, x: CGFloat, y: CGFloat)] = [(0, 0, 0), (0.3, -1.5, 0.5), (0.6, 1.5, -0.5), (1, 0, 0)]
        let part = progress - progress.rounded(.down)
        guard part > 0, let index = stops.dropFirst().firstIndex(where: { part <= $0.at }) else { return ProjectionTransform() }
        let from = stops[index - 1], to = stops[index]
        let step = ((part - from.at) / (to.at - from.at) * 3).rounded(.down) / 3
        return ProjectionTransform(CGAffineTransform(translationX: from.x + (to.x - from.x) * step,
                                                     y: from.y + (to.y - from.y) * step))
    }
}

extension View {
    /// Menu entries (grain only) and index rows (grain and shake).
    func rowHover(shakes: Bool = true) -> some View { modifier(HoverGrain(kind: .row, shakes: shakes)) }
    func tileHover() -> some View { modifier(HoverGrain(kind: .tile, shakes: true)) }
    func burst(on isPressed: Bool) -> some View { modifier(PressBurst(isPressed: isPressed)) }
}
