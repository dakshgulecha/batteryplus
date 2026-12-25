import WebKit

// The drawing uses SVG filters for its wobble and crayon grain, which only WebKit can draw.
final class Drawer: NSObject, WKNavigationDelegate {
    let folder: URL
    init(folder: URL) { self.folder = folder }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let settings = WKSnapshotConfiguration()
            settings.snapshotWidth = 1024
            view.takeSnapshot(with: settings) { image, error in
                guard let image else { fatalError("Couldn't draw the icon: \(String(describing: error))") }
                self.save(image)
                exit(0)
            }
        }
    }

    private func save(_ image: NSImage) {
        for points in [16, 32, 128, 256, 512] {
            for density in [1, 2] {
                let pixels = points * density
                let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                               bytesPerRow: 0, bitsPerPixel: 0)!
                picture.size = NSSize(width: pixels, height: pixels)
                let context = NSGraphicsContext(bitmapImageRep: picture)!
                context.imageInterpolation = .high
                NSGraphicsContext.current = context
                image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
                let name = density == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                try! picture.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let frame = NSRect(x: 0, y: 0, width: 1024, height: 1024)
let view = WKWebView(frame: frame)
view.setValue(false, forKey: "drawsBackground")
let drawer = Drawer(folder: URL(fileURLWithPath: CommandLine.arguments[2]))
view.navigationDelegate = drawer
let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
window.isOpaque = false
window.backgroundColor = .clear
window.contentView = view
let drawing = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
view.loadHTMLString("<body style='margin:0;background:transparent'>\(drawing)</body>", baseURL: nil)
app.run()
