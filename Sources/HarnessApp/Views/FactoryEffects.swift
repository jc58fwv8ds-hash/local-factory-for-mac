import SwiftUI

/// Mock v2 effects: hover grain + shake, click sand-crumble, orbiting light while inferring.

private func grainDots(_ context: GraphicsContext, size: CGSize, seed: Int, count: Int, alpha: Double) {
    var state = UInt64(bitPattern: Int64(seed &* 2654435761 + 1))
    func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
    for _ in 0..<count {
        let x = next() * size.width, y = next() * size.height
        let shade = next()
        context.fill(
            Path(CGRect(x: x, y: y, width: 1.3, height: 1.3)),
            with: .color(Color(white: shade).opacity(alpha)))
    }
}

struct HoverGrainShake: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .offset(x: hovering ? jitter : 0, y: hovering ? -jitter : 0)
            .overlay {
                if hovering {
                    TimelineView(.animation(minimumInterval: 0.12)) { timeline in
                        Canvas { context, size in
                            grainDots(context, size: size,
                                      seed: Int(timeline.date.timeIntervalSinceReferenceDate * 8),
                                      count: 260, alpha: 0.20)
                        }
                    }
                    .blendMode(.overlay)
                    .allowsHitTesting(false)
                }
            }
            .onHover { hovering = $0 }
    }
    private var jitter: CGFloat { 0.8 }
}

struct SandCrumble: ViewModifier {
    @State private var burst: Date?
    func body(content: Content) -> some View {
        content
            .overlay {
                if let burst {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        Canvas { context, size in
                            let t = timeline.date.timeIntervalSince(burst)
                            guard t < 0.8 else { return }
                            var state: UInt64 = 88172645463325252
                            func next() -> Double {
                                state = state &* 6364136223846793005 &+ 1442695040888963407
                                return Double(state >> 33) / Double(1 << 31)
                            }
                            for _ in 0..<140 {
                                let ox = next() * size.width
                                let oy = next() * size.height
                                let vx = (next() - 0.5) * 26
                                let vy = next() * 18
                                let x = ox + vx * t
                                let y = oy + vy * t + 190 * t * t
                                let fade = max(0, 1 - t / 0.8)
                                context.fill(
                                    Path(CGRect(x: x, y: y, width: 1.6, height: 1.6)),
                                    with: .color(Color(white: 0.25 + next() * 0.65).opacity(0.85 * fade)))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                burst = Date()
                Task {
                    try? await Task.sleep(for: .milliseconds(850))
                    burst = nil
                }
            })
    }
}

struct OrbitingLight: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let angle = Angle.degrees(
                        timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 5.5) / 5.5 * 360)
                    Rectangle()
                        .strokeBorder(
                            AngularGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .white.opacity(0.95), location: 0.07),
                                    .init(color: Color(red: 0.65, green: 0.80, blue: 1).opacity(0.75), location: 0.13),
                                    .init(color: Color(red: 1, green: 0.75, blue: 0.90).opacity(0.55), location: 0.19),
                                    .init(color: Color(red: 0.75, green: 1, blue: 0.88).opacity(0.45), location: 0.24),
                                    .init(color: .clear, location: 0.32),
                                    .init(color: .clear, location: 0.54),
                                    .init(color: .white.opacity(0.65), location: 0.63),
                                    .init(color: Color(red: 1, green: 0.84, blue: 0.67).opacity(0.5), location: 0.70),
                                    .init(color: Color(red: 0.75, green: 0.71, blue: 1).opacity(0.55), location: 0.77),
                                    .init(color: .clear, location: 0.86),
                                ],
                                center: .center, angle: angle),
                            lineWidth: 1.5)
                        .shadow(color: Color(red: 0.67, green: 0.76, blue: 1).opacity(0.35), radius: 14)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func hoverGrainShake() -> some View { modifier(HoverGrainShake()) }
    func sandCrumble() -> some View { modifier(SandCrumble()) }
    func orbitingLight(active: Bool) -> some View { modifier(OrbitingLight(active: active)) }
}
