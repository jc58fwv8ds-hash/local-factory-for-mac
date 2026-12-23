import AppKit
import SwiftUI

/// The work area's ground, drawn once behind whatever screen is open: the grey glass sheet with its lines and inner glow,
/// the shadow it casts on the sidebar, the grain, and the light that runs around its edge while a model is at work.
struct FactoryStage: View {
    let store: WorkspaceStore
    @State private var isLit = false

    var body: some View {
        StageSurface(isLit: isLit)
            .task(id: isWorking) {
                if isWorking { isLit = true; return }
                // One job is many model calls with short gaps between them. The light stays on across a gap, or it went
                // dark and started again at every call.
                try? await Task.sleep(for: .milliseconds(1_200))
                if !Task.isCancelled { isLit = false }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var isWorking: Bool {
        store.isGeneratingSelectedProject
            || store.chatChanges.values.contains { $0.status == .running }
            || store.imageChanges.values.contains { if case .running = $0.status { true } else { false } }
            || InferenceIndicator.shared.isActive
            || AgentStore.shared.isRunning
            || store.computerOperator.isBusy
    }
}

private struct StageSurface: NSViewRepresentable {
    let isLit: Bool
    func makeNSView(context: Context) -> StageView { StageView() }
    func updateNSView(_ view: StageView, context: Context) { view.isLit = isLit }
}

/// All of it in Core Animation layers. The light turns in the window server, so it keeps its pace while the main thread
/// is busy with a streaming reply.
final class StageView: NSView {
    var isLit = false { didSet { if isLit != oldValue { showLight() } } }

    private let fall = CALayer()
    private let leak = CALayer()
    private let outside = CAShapeLayer()
    private let leakOutside = CAShapeLayer()
    private let glass = CAGradientLayer()
    private let inner = CALayer()
    private let innerGlow = CALayer()
    private let topLine = CALayer()
    private let leftLine = CALayer()
    private let grain = GrainView(kind: .stage)
    private let light = CALayer()
    private let edges = (0..<4).map { _ in StageEdge() }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = false
        guard let root = layer else { return }
        root.masksToBounds = false
        root.backgroundColor = nil

        fall.shadowColor = .black
        fall.shadowOpacity = 0.45
        fall.shadowRadius = 24
        fall.shadowOffset = CGSize(width: -24, height: 0)
        outside.fillRule = .evenOdd
        fall.mask = outside

        leak.shadowColor = Self.color(170, 195, 255)
        leak.shadowOpacity = 0.30
        leak.shadowRadius = 35
        leak.shadowOffset = CGSize(width: -34, height: 0)
        leakOutside.fillRule = .evenOdd
        leak.mask = leakOutside

        glass.backgroundColor = Self.color(5, 5, 5)
        glass.colors = [Self.color(215, 225, 240, 0.17), Self.color(175, 185, 205, 0.09), Self.color(150, 160, 185, 0.07)]
        glass.locations = [0, 0.55, 1]

        inner.masksToBounds = true
        innerGlow.shadowColor = Self.color(140, 180, 255)
        innerGlow.shadowOpacity = 0.10
        innerGlow.shadowRadius = 35
        innerGlow.shadowOffset = .zero
        inner.addSublayer(innerGlow)

        topLine.backgroundColor = CGColor(gray: 1, alpha: 0.38)
        leftLine.backgroundColor = CGColor(gray: 1, alpha: 0.20)
        light.opacity = 0
        edges.forEach { light.addSublayer($0) }

        for part in [fall, glass, inner, topLine, leftLine] { root.addSublayer(part) }
        addSubview(grain)
        light.addSublayer(leak)
        root.addSublayer(light)
        light.zPosition = 1
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let box = bounds
        let far = box.insetBy(dx: -400, dy: -400)
        for part in [fall, glass, inner, innerGlow, light, leak] { part.frame = box }
        fall.shadowPath = CGPath(rect: box, transform: nil)
        leak.shadowPath = CGPath(rect: box.insetBy(dx: 12, dy: 12), transform: nil)
        let hole = CGMutablePath()
        hole.addRect(far)
        hole.addRect(box)
        outside.path = hole
        leakOutside.path = hole
        innerGlow.shadowPath = Self.frame(around: box, outTo: box.insetBy(dx: -200, dy: -200))
        (glass.startPoint, glass.endPoint) = Self.line(degrees: 155, in: box.size)
        topLine.frame = CGRect(x: 0, y: 0, width: box.width, height: 1)
        leftLine.frame = CGRect(x: 0, y: 0, width: 1, height: box.height)
        grain.frame = box

        let width: CGFloat = 1.5
        let strips = [CGRect(x: 0, y: 0, width: box.width, height: width),
                      CGRect(x: 0, y: box.height - width, width: box.width, height: width),
                      CGRect(x: 0, y: width, width: width, height: box.height - width * 2),
                      CGRect(x: box.width - width, y: width, width: width, height: box.height - width * 2)]
        for (edge, strip) in zip(edges, strips) { edge.place(strip, in: box) }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, isLit { edges.forEach { $0.turn() } }
    }

    private func showLight() {
        if isLit { edges.forEach { $0.turn() } }
        let from = light.presentation()?.opacity ?? light.opacity
        let to: Float = isLit ? 1 : 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = isLit ? 0.35 : 0.6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isLit else { return }
                self.edges.forEach { $0.stop() }
            }
        }
        light.opacity = to
        light.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    private static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }

    /// A frame with the box as its hole, for a shadow that falls inwards.
    private static func frame(around box: CGRect, outTo outer: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.addRect(outer)
        path.move(to: CGPoint(x: box.minX, y: box.minY))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.closeSubpath()
        return path
    }

    /// The end points of a CSS `linear-gradient` of that angle, in the layer's unit square.
    private static func line(degrees: CGFloat, in size: CGSize) -> (CGPoint, CGPoint) {
        guard size.width > 0, size.height > 0 else { return (.zero, CGPoint(x: 1, y: 1)) }
        let angle = degrees * .pi / 180
        let dx = sin(angle), dy = -cos(angle)
        let half = (abs(size.width * sin(angle)) + abs(size.height * cos(angle))) / 2
        return (CGPoint(x: 0.5 - dx * half / size.width, y: 0.5 - dy * half / size.height),
                CGPoint(x: 0.5 + dx * half / size.width, y: 0.5 + dy * half / size.height))
    }
}

/// One edge's strip of the turning light. Four clipped strips instead of one masked ring: only the strips are drawn, so
/// the light costs next to nothing while a model has the graphics processor.
private final class StageEdge: CALayer {
    private let sweep = CAGradientLayer()

    override init() {
        super.init()
        masksToBounds = true
        sweep.type = .conic
        sweep.startPoint = CGPoint(x: 0.5, y: 0.5)
        sweep.endPoint = CGPoint(x: 0.5, y: 0)
        let stops: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
            (255, 255, 255, 0, 0), (255, 255, 255, 0.95, 0.07), (165, 205, 255, 0.75, 0.13), (255, 190, 230, 0.55, 0.19),
            (190, 255, 225, 0.45, 0.24), (190, 255, 225, 0, 0.32), (255, 255, 255, 0, 0.54), (255, 255, 255, 0.65, 0.63),
            (255, 215, 170, 0.5, 0.70), (190, 180, 255, 0.55, 0.77), (190, 180, 255, 0, 0.86), (190, 180, 255, 0, 1),
        ]
        sweep.colors = stops.map { CGColor(srgbRed: $0.0 / 255, green: $0.1 / 255, blue: $0.2 / 255, alpha: $0.3) }
        sweep.locations = stops.map { NSNumber(value: $0.4) }
        addSublayer(sweep)
    }

    override init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func place(_ strip: CGRect, in box: CGRect) {
        frame = strip
        let side = hypot(box.width, box.height)
        sweep.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        sweep.position = CGPoint(x: box.midX - strip.minX, y: box.midY - strip.minY)
    }

    func turn() {
        guard sweep.animation(forKey: "turn") == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = 2 * Double.pi
        turn.duration = 5.5
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        sweep.add(turn, forKey: "turn")
    }

    func stop() { sweep.removeAnimation(forKey: "turn") }
}
