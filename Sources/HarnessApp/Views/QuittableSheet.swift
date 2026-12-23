import AppKit
import SwiftUI

/// The app can be quit while this sheet is open (2026-12-24: ⌘Q did nothing for as long as a run went on, with no word why).
/// A run that is stopped by it is told at the next start (AutopilotRun).
struct QuittableSheet: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Anchor() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.preventsApplicationTerminationWhenModal = false
        }
    }
}
