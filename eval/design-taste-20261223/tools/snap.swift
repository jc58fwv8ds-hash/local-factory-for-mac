// usage: snap <url> <width> <height> <out.png> [js file] : a page as a browser window of that size shows it, and what the script answers.
// Its own empty data store: no cookie or login of the user's.
import AppKit
import WebKit
let a = CommandLine.arguments
final class Page: NSObject, WKNavigationDelegate {
    let view: WKWebView, window: NSWindow
    override init() {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        let size = NSRect(x: 0, y: 0, width: Double(a[2])!, height: Double(a[3])!)
        view = WKWebView(frame: size, configuration: c)
        window = NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false)
        super.init(); window.contentView = view; view.navigationDelegate = self
        view.load(URLRequest(url: URL(string: a[1])!))
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.take() } }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { print("failed", e); exit(1) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { print("failed", e); exit(1) }
    func take() {
        let c = WKSnapshotConfiguration(); c.snapshotWidth = NSNumber(value: Double(a[2])! * 2)
        view.takeSnapshot(with: c) { image, error in
            guard let image, let t = image.tiffRepresentation, let rep = NSBitmapImageRep(data: t) else { print("no picture", error as Any); exit(1) }
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[4])); print("picture", rep.pixelsWide, rep.pixelsHigh)
            guard a.count > 5 else { exit(0) }
            self.view.evaluateJavaScript(try! String(contentsOfFile: a[5], encoding: .utf8)) { r, e in print(r ?? e as Any); exit(0) }
        }
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let page = Page()
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("too slow"); exit(1) }
app.run()
