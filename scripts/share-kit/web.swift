import AppKit
import WebKit
// web png|pdf in.html out width — renders a local HTML file with WebKit (light appearance).
let a = CommandLine.arguments
let mode = a[1], input = URL(fileURLWithPath: a[2]), out = URL(fileURLWithPath: a[3]), width = CGFloat(Double(a[4]) ?? 800)
let app = NSApplication.shared
app.appearance = NSAppearance(named: .aqua)
final class Loader: NSObject, WKNavigationDelegate {
    let view: WKWebView
    init(width: CGFloat) {
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: 800))
        view.appearance = NSAppearance(named: .aqua)
        super.init(); view.navigationDelegate = self
    }
    func webView(_ w: WKWebView, didFinish _: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            w.evaluateJavaScript("document.documentElement.scrollHeight") { h, _ in
                let height = CGFloat((h as? Double) ?? 800)
                w.frame.size.height = height
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if mode == "pdf" {
                        let c = WKPDFConfiguration(); c.rect = CGRect(x: 0, y: 0, width: w.frame.width, height: height)
                        w.createPDF(configuration: c) { r in if case .success(let d) = r { try? d.write(to: out) }; exit(0) }
                    } else {
                        let c = WKSnapshotConfiguration(); c.rect = CGRect(x: 0, y: 0, width: w.frame.width, height: height)
                        w.takeSnapshot(with: c) { img, _ in
                            if let img, let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t) {
                                try? r.representation(using: .png, properties: [:])?.write(to: out) }
                            exit(0)
                        }
                    }
                }
            }
        }
    }
}
let loader = Loader(width: width)
let win = NSWindow(contentRect: loader.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
win.contentView = loader.view
loader.view.loadFileURL(input, allowingReadAccessTo: input.deletingLastPathComponent().deletingLastPathComponent())
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { print("timeout"); exit(1) }
app.run()
