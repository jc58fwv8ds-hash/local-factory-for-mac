import AppKit
import SwiftUI

/// The window's own top line: three thin circles that close, minimise and fill the screen, the name in the middle and
/// the line at the right that opens and closes the left column. The system's title bar and its buttons are hidden.
struct ShellTopBar: View {
    @Binding var isSidebarVisible: Bool
    @State private var handle = WindowHandle()

    var body: some View {
        ZStack {
            WindowGrip(handle: handle)
            Text("LOCAL FACTORY")
                .font(.harness(size: 11)).tracking(4.6).foregroundStyle(FactoryDesign.brand)
                .allowsHitTesting(false)
            HStack(spacing: 0) {
                circle("ウインドウを閉じる") { $0.performClose(nil) }
                circle("しまう") { $0.miniaturize(nil) }
                circle("全画面にする／戻す") { $0.toggleFullScreen(nil) }
                Spacer(minLength: 0)
                Button { isSidebarVisible.toggle() } label: {
                    Text("―").font(.harness(size: 14)).foregroundStyle(FactoryDesign.dim)
                        .padding(.horizontal, 6).padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isSidebarVisible ? "左の欄を閉じる" : "左の欄を開く")
                .accessibilityLabel(isSidebarVisible ? "左の欄を閉じる" : "左の欄を開く")
                .padding(.trailing, -6)
            }
            .padding(.leading, 16.5).padding(.trailing, 20)
        }
        .frame(height: 44)
        .factoryLine(.bottom, FactoryDesign.hairline)
    }

    private func circle(_ name: String, _ action: @escaping (NSWindow) -> Void) -> some View {
        Button { if let window = handle.window { action(window) } } label: {
            Circle().strokeBorder(FactoryDesign.lightLine, lineWidth: 1).frame(width: 10, height: 10)
                .padding(.horizontal, 3.5).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name).accessibilityLabel(name)
    }
}

@MainActor
final class WindowHandle {
    weak var window: NSWindow?
}

/// Moves the window like a title bar does, and keeps the system's own buttons hidden.
private struct WindowGrip: NSViewRepresentable {
    let handle: WindowHandle
    func makeNSView(context: Context) -> GripView { GripView(handle: handle) }
    func updateNSView(_ view: GripView, context: Context) { view.hideSystemButtons() }
}

private final class GripView: NSView {
    private let handle: WindowHandle

    init(handle: WindowHandle) {
        self.handle = handle
        super.init(frame: .zero)
        // The system shows its buttons again after full screen.
        for name in [NSWindow.didExitFullScreenNotification, NSWindow.didEnterFullScreenNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(hideSystemButtons), name: name, object: nil)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        handle.window = window
        hideSystemButtons()
    }

    @objc func hideSystemButtons() {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(kind)?.isHidden = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
    }
}
