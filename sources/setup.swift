import WebKit

// The window shown on first launch. The drawing is a web page, because its wobbly lines need SVG filters.
@MainActor
final class Setup: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = Setup()
    // What was clicked in the menu, if that's why the window opened.
    enum Reason: String { case lowPower, limits }

    static let window_id = NSUserInterfaceItemIdentifier("setup")

    private var icon_hidden = false
    private var controls_allowed = false
    private var waiting = false
    private var declined = false
    private var reason: Reason?
    private var window: SetupWindow?
    private var page: SetupPage?
    private var is_drawn = false
    private var timer: Timer?
    private var on_approval: (() -> Void)?

    var is_complete: Bool { icon_hidden && controls_allowed }

    func showOnFirstLaunch() {
        guard Monitor.shared.reading != nil else { return }
        if CommandLine.arguments.contains("--setup") {
            return show()
        }
        check()
        if !UserDefaults.standard.bool(forKey: "setupShown"), !is_complete {
            show()
        }
    }

    func show(for reason: Reason? = nil, on_approval: (() -> Void)? = nil) {
        self.reason = reason
        UserDefaults.standard.set(true, forKey: "setupShown")
        self.on_approval = on_approval
        if !waiting {
            declined = false
        }
        check()
        if window == nil {
            makeWindow()
        }
        startChecking()
        if is_drawn {
            draw()
            present()
        }
    }

    func close() {
        on_approval = nil
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        page?.configuration.userContentController.removeAllScriptMessageHandlers()
        window = nil
        page = nil
        is_drawn = false
        // Back to only the menu bar.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    private func approve() {
        guard !waiting else { return }
        waiting = true
        declined = false
        draw()
        Task {
            let approved = await Task.detached { Permission.request() }.value
            waiting = false
            declined = !approved
            check()
            draw()
            stayOnTop()
            if approved {
                on_approval?()
                on_approval = nil
            }
        }
    }

    private func makeWindow() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(self, name: "setup")
        let page = SetupPage(frame: NSRect(x: 0, y: 0, width: 430, height: 510), configuration: configuration)
        page.navigationDelegate = self
        page.wantsLayer = true
        page.layer?.cornerRadius = 22
        page.layer?.cornerCurve = .continuous
        page.layer?.masksToBounds = true
        let window = SetupWindow(
            contentRect: page.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = page
        window.identifier = Self.window_id
        window.title = "Battery+"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.appearance = NSAppearance(named: .aqua)
        window.center()
        self.window = window
        self.page = page
        if let url = Bundle.main.url(forResource: "setup", withExtension: "html") {
            page.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    // The window waits for the drawing, so it never flashes up empty.
    func webView(_ web_view: WKWebView, didFinish navigation: WKNavigation!) {
        guard web_view === page else { return }
        is_drawn = true
        draw()
        present()
    }

    func webView(_ web_view: WKWebView, decidePolicyFor action: WKNavigationAction) async
        -> WKNavigationActionPolicy
    {
        action.navigationType == .other && !is_drawn ? .allow : .cancel
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let buttons = body["buttons"] as? [[Double]] {
            page?.buttons = buttons.filter { $0.count == 4 }.map {
                NSRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3])
            }
        }
        switch body["click"] as? String {
        case "icon": OriginalIcon.openSettings()
        case "allow": approve()
        case "done", "later": close()
        default: break
        }
    }

    // During setup, Battery+ is in the Dock and Command-Tab, so the window can always be found again.
    private func present() {
        NSApplication.shared.setActivationPolicy(.regular)
        bringForward()
        window?.makeFirstResponder(page)
    }

    // When the password box closes, macOS goes back to another app, sometimes a moment later.
    // Staying above everything for a few seconds means the result is always seen.
    private func stayOnTop() {
        guard let window else { return }
        window.level = .floating
        bringForward()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !NSApplication.shared.isActive {
                bringForward()
            }
            try? await Task.sleep(for: .seconds(5))
            window.level = .normal
        }
    }

    func bringForward() {
        guard is_drawn, let window else { return }
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func draw() {
        guard is_drawn else { return }
        let state: [String: Any] = [
            "icon": icon_hidden,
            "controls": controls_allowed,
            "waiting": waiting,
            "declined": declined,
            "limits": ChargeLimit.can_go_lower,
            "reason": reason?.rawValue ?? "",
        ]
        page?.callAsyncJavaScript("show(state)", arguments: ["state": state], in: nil, in: .page)
    }

    private func check() {
        let hidden = OriginalIcon.is_hidden
        let allowed = Permission.is_complete
        guard hidden != icon_hidden || allowed != controls_allowed else { return }
        // Shows the tick without taking focus away from System Settings.
        if hidden, !icon_hidden, window?.isVisible == true {
            window?.orderFrontRegardless()
        }
        icon_hidden = hidden
        controls_allowed = allowed
        draw()
    }

    private func startChecking() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }
}

final class SetupWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// Dragging anywhere but a button moves the window.
final class SetupPage: WKWebView {
    var buttons: [NSRect] = []

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        var point = convert(event.locationInWindow, from: nil)
        if !isFlipped {
            point.y = bounds.height - point.y
        }
        if buttons.contains(where: { $0.contains(point) }) {
            super.mouseDown(with: event)
        } else {
            window?.performDrag(with: event)
        }
    }
}
