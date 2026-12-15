import SwiftUI

/// Mock v2 effects: hover grain + shake, click sand-crumble, orbiting light while inferring.
///
/// Verified against the mock (2026-12-15): the first cut was invisible in the real app —
/// the grain used `.overlay` blending (a no-op over pure black and over the white selected
/// row), the shake was a constant 0.8pt offset, and the crumble particles were clipped to
/// the row's own bounds while the row itself stayed put. Grain is now plain alpha (visible
/// on black and white alike), the shake actually oscillates, and a click hides the content
/// while its grains fall past the bottom edge, then fades it back like the mock's shatter.

private func grainDots(_ context: GraphicsContext, size: CGSize, seed: Int, count: Int, alpha: Double) {
    var state = UInt64(bitPattern: Int64(seed &* 2654435761 + 1))
    func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
    for _ in 0..<count {
        let x = next() * size.width, y = next() * size.height
        // Mix dark and light grains so the noise reads on the white hover fill
        // and on the black ground alike.
        let shade = next() < 0.5 ? next() * 0.25 : 0.75 + next() * 0.25
        context.fill(
            Path(CGRect(x: x, y: y, width: 1.4, height: 1.4)),
            with: .color(Color(white: shade).opacity(alpha)))
    }
}

struct HoverGrainShake: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .overlay {
                if hovering {
                    TimelineView(.animation(minimumInterval: 0.09)) { timeline in
                        Canvas { context, size in
                            grainDots(context, size: size,
                                      seed: Int(timeline.date.timeIntervalSinceReferenceDate * 11),
                                      count: 320, alpha: 0.28)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .modifier(ShakeWhileHovering(hovering: hovering))
            .onHover { hovering = $0 }
    }
}

/// The mock's `burst`: a few frames of ±1.5px jitter when the pointer lands,
/// then still. A constant offset (the first cut) reads as a layout shift, not a shake.
private struct ShakeWhileHovering: ViewModifier {
    let hovering: Bool
    @State private var burstStart: Date?
    func body(content: Content) -> some View {
        Group {
            if hovering, let burstStart {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSince(burstStart)
                    let step = Int(t / 0.06)
                    let dx: CGFloat = t > 0.24 ? 0 : (step % 2 == 0 ? -1.4 : 1.4)
                    let dy: CGFloat = t > 0.24 ? 0 : (step % 2 == 0 ? 0.5 : -0.5)
                    content.offset(x: dx, y: dy)
                }
            } else {
                content
            }
        }
        .onChange(of: hovering) { _, now in burstStart = now ? Date() : nil }
    }
}

struct SandCrumble: ViewModifier {
    @State private var burst: Date?
    @State private var crumbled = false
    func body(content: Content) -> some View {
        content
            .opacity(crumbled ? 0 : 1)
            .overlay(alignment: .top) {
                if let burst {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                            Canvas { context, size in
                                let t = timeline.date.timeIntervalSince(burst)
                                guard t < 0.9 else { return }
                                var state: UInt64 = 88172645463325252
                                func next() -> Double {
                                    state = state &* 6364136223846793005 &+ 1442695040888963407
                                    return Double(state >> 33) / Double(1 << 31)
                                }
                                // Grains start across the whole content and fall
                                // below it; the canvas is taller than the content
                                // so the fall is not clipped at its bottom edge.
                                for _ in 0..<260 {
                                    let ox = next() * geo.size.width
                                    let oy = next() * geo.size.height
                                    let vx = (next() - 0.5) * 30
                                    let vy = next() * 22
                                    let x = ox + vx * t
                                    let y = oy + vy * t + 210 * t * t
                                    let fade = max(0, 1 - t / 0.9)
                                    let shade = next() < 0.45 ? next() * 0.3 : 0.65 + next() * 0.35
                                    let grain = 1.6 + next() * 1.6
                                    context.fill(
                                        Path(CGRect(x: x, y: y, width: grain, height: grain)),
                                        with: .color(Color(white: shade).opacity(0.9 * fade)))
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height + 190)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                burst = Date()
                crumbled = true
                Task {
                    try? await Task.sleep(for: .milliseconds(620))
                    withAnimation(.easeOut(duration: 0.4)) { crumbled = false }
                    try? await Task.sleep(for: .milliseconds(420))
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
