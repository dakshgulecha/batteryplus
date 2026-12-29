import AppKit

// macOS lines the menu up with the menu bar icon again whenever either one changes size, and near the edge of
// the screen it flips the menu to the other side. This keeps an open menu where it is.
@MainActor
final class MenuPlacement {
    static let shared = MenuPlacement()
    private var held_x: CGFloat?
    private var is_moving = false

    func start() {
        let center = NotificationCenter.default
        let changes = [
            NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification,
        ]
        for name in changes {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] notice in
                MainActor.assumeIsolated { self?.settle(notice.object as? NSWindow) }
            }
        }
        let closed = NSWindow.didResignKeyNotification
        center.addObserver(forName: closed, object: nil, queue: nil) { [weak self] notice in
            MainActor.assumeIsolated {
                if let self, self.isMenu(notice.object as? NSWindow) {
                    self.held_x = nil
                }
            }
        }
    }

    private func isMenu(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.identifier != Setup.window_id && window.frame.width == Panel.width
    }

    private func settle(_ window: NSWindow?) {
        guard !is_moving, let window, isMenu(window), let screen = window.screen ?? NSScreen.main else {
            return
        }
        if !window.isVisible {
            held_x = nil
        }
        let icon = NSApplication.shared.windows.first { $0.className.contains("StatusBar") }
        let menu_x = MenuPosition.x(
            for: window.frame,
            icon_width: icon?.frame.width ?? 0,
            mouse: NSEvent.mouseLocation,
            screen: screen.frame
        )
        if held_x == nil {
            Monitor.shared.hover.menuOpened(at: window.frame)
        }
        let x = held_x ?? menu_x
        if window.isVisible {
            held_x = x
        }
        guard window.frame.minX != x else { return }
        is_moving = true
        window.setFrameOrigin(NSPoint(x: x, y: window.frame.minY))
        is_moving = false
    }
}
