import AppKit

// Draws the text in the menu bar, and swaps "time left" and "when it runs out" while hovering over the time.
// macOS 27 draws the menu bar in another process, and doesn't pass on hovering or say where the item is.
// It does line the menu up with the item, so opening the menu shows where to watch for the pointer.
@MainActor
final class MenuBarHover: NSObject {
    private let item: MenuBarItem
    private weak var button: NSStatusBarButton?
    private var label: MenuBarText?
    private var timer: Timer?
    private var area = 0.0...0.0
    private var monitors: [Any] = []
    private var title_watcher: NSKeyValueObservation?
    private var gets_events = false
    // How far the item's right edge is from the right of the screen. The menu bar is lined up on that side.
    private var inset: Double? = UserDefaults.standard.object(forKey: "menuBarInset") as? Double {
        didSet {
            UserDefaults.standard.set(inset, forKey: "menuBarInset")
        }
    }
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    init(item: MenuBarItem) {
        self.item = item
        super.init()
        item.changed = { [weak self] in self?.update() }
    }

    // Called now and then, because macOS can make a new button.
    func attach() {
        guard button?.window == nil else { return }
        let bars = NSApplication.shared.windows.filter { $0.className.contains("StatusBar") }
        guard let found = bars.lazy.compactMap({ $0.contentView.flatMap(Self.button) }).first else { return }

        button = found
        label?.removeFromSuperview()
        let label = MenuBarText(frame: found.bounds)
        label.autoresizingMask = [.width, .height]
        found.addSubview(label)
        self.label = label
        item.is_drawn = true
        update()
        watchPointer()
        title_watcher = found.observe(\.attributedTitle) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.label?.needsDisplay = true }
        }
        found.addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self
            )
        )
    }

    private static func button(in view: NSView) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton {
            return button
        }
        return view.subviews.lazy.compactMap(button).first
    }

    private func watchPointer() {
        guard monitors.isEmpty else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    private var screen_with_pointer: NSRect? {
        NSScreen.screens.map(\.frame).first { NSMouseInRect(pointer(), $0, false) }
    }

    // The frame is where macOS put the menu, before Battery+ moves it.
    func menuOpened(at frame: NSRect) {
        guard let width = button?.bounds.width, let screen = screen_with_pointer,
            let left = MenuPosition.iconLeft(menu: frame, icon_width: width, mouse: pointer())
        else { return }
        inset = screen.maxX - left - width
    }

    private func pointerMoved() {
        guard !gets_events, timer == nil, let inset, let button, item.labels.swap != nil else { return }
        guard let screen = screen_with_pointer, pointer().y >= screen.maxY - 30 else { return }
        let x = pointer().x - (screen.maxX - inset - button.bounds.width)
        if (0...button.bounds.width).contains(x) {
            moved(to: button.convert(NSPoint(x: x, y: 0), to: nil).x)
        }
    }

    private func arrived(_ event: NSEvent) {
        gets_events = true
        moved(to: event.locationInWindow.x)
    }

    @objc func mouseEntered(with event: NSEvent) {
        arrived(event)
    }
    @objc func mouseMoved(with event: NSEvent) {
        arrived(event)
    }
    // The timer notices the pointer leaving. The item changes size under it, so this can't be trusted.
    @objc func mouseExited(with event: NSEvent) {}

    func moved(to window_x: Double) {
        guard timer == nil, let button, let label, let time = label.time_frame else { return }
        let x = Double(button.convert(NSPoint(x: window_x, y: 0), from: nil).x)
        guard (time.minX - 4...time.maxX + 4).contains(x) else { return }
        let left = pointer().x - x + time.minX
        area = (left - 4)...(left + time.width + 4)
        follow(true)
    }

    private func follow(_ is_over: Bool) {
        timer?.invalidate()
        timer = nil
        label?.is_other = is_over
        guard is_over else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        let point = pointer()
        let top = screen_with_pointer?.maxY ?? point.y
        if !area.contains(point.x) || point.y < top - 40 {
            follow(false)
        }
    }

    private func update() {
        label?.labels = item.labels
        if item.labels.swap == nil, timer != nil {
            follow(false)
        }
    }
}
