import AppKit

// The text beside the battery. On hover, the time rolls to the other one and back, digit by digit.
final class MenuBarText: NSView {
    var is_other = false {
        didSet {
            if is_other != oldValue {
                start()
            }
        }
    }
    var labels = MenuBarLabels() {
        didSet {
            if labels != oldValue {
                needsDisplay = true
            }
        }
    }
    private var progress = 0.0
    private var last: Date?
    private var timer: Timer?
    // The same lettering as the rest of the menu bar.
    private let look: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0)]
    private static let duration = 0.28
    private static let stagger = 0.12
    private static let distance = 11.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        nil
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // Where the normal time is.
    var time_frame: NSRect? {
        guard let swap = labels.swap, let starts else { return nil }
        return NSRect(
            x: starts[swap.index],
            y: 0,
            width: MenuBarSpacing.ink(labels.parts[swap.index]).width,
            height: bounds.height
        )
    }

    // Evenly between the battery and the next icon. The spaces in the button keep the room for it.
    private var starts: [Double]? {
        guard !labels.parts.isEmpty, let button = superview as? NSButton,
            let cell = button.cell as? NSButtonCell
        else { return nil }
        let space = cell.titleRect(forBounds: button.bounds)
        let width = button.attributedTitle.size().width
        let start = space.minX + max(0, (space.width - width) / 2)
        return MenuBarSpacing.starts(
            labels.parts,
            from: start - MenuBarSpacing.before,
            to: start + width + MenuBarSpacing.after
        )
    }

    private func width(_ text: String) -> Double {
        NSAttributedString(string: text, attributes: look).size().width
    }

    private func start() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            progress = is_other ? 1 : 0
        }
        last = .now
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        step()
    }

    private func step() {
        let now = Date.now
        let change = now.timeIntervalSince(last ?? now) / Self.duration
        last = now
        progress = is_other ? min(1, progress + change) : max(0, progress - change)
        needsDisplay = true
        guard progress == (is_other ? 1 : 0) || superview == nil else { return }
        timer?.invalidate()
        timer = nil
    }

    override func draw(_ dirty_rect: NSRect) {
        guard let starts else { return }
        for (index, part) in labels.parts.enumerated() where index != labels.swap?.index {
            draw(part, at: starts[index] - MenuBarSpacing.ink(part).start)
        }
        guard let swap = labels.swap, let time = time_frame else { return }
        let normal = labels.parts[swap.index]
        let other = swap.other
        let ink = MenuBarSpacing.ink(other)
        // Around the same middle, as long as it fits.
        let normal_start = time.minX - MenuBarSpacing.ink(normal).start
        let other_start = min(time.midX - ink.width / 2, bounds.width - ink.width) - ink.start
        let count = max(normal.count, other.count)
        for index in 0..<count {
            // Each digit starts a little after the one before it.
            let part = progress * (1 + Self.stagger * Double(count - 1)) - Self.stagger * Double(index)
            let bounded = min(1, max(0, part))
            let eased = bounded * bounded * (3 - 2 * bounded)
            draw(normal, index, at: normal_start, lift: Self.distance * eased, alpha: 1 - eased)
            draw(other, index, at: other_start, lift: -Self.distance * (1 - eased), alpha: eased)
        }
    }

    private func draw(_ text: String, _ index: Int, at x: Double, lift: Double, alpha: Double) {
        guard index < text.count, alpha > 0 else { return }
        let end = text.index(text.startIndex, offsetBy: index)
        draw(String(text[end]), at: x + width(String(text[..<end])), lift: lift, alpha: alpha)
    }

    private func draw(_ text: String, at x: Double, lift: Double = 0, alpha: Double = 1) {
        var style = look
        style[.foregroundColor] = NSColor.labelColor.withAlphaComponent(alpha)
        let drawn = NSAttributedString(string: text, attributes: style)
        // The menu bar sets its text a little above the middle.
        drawn.draw(at: NSPoint(x: x, y: (bounds.height - drawn.size().height) / 2 + 1 + lift))
    }
}
