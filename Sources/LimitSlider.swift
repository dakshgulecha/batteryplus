import SwiftUI

@MainActor
final class LimitSlider: NSObject, ObservableObject {
    @Published private(set) var position = 0.0
    private(set) var isDragging = false
    private var target: Double?
    private var isPlaced = false
    private var link: CADisplayLink?
    private var start = 0.0
    private var began: CFTimeInterval?
    private static let duration = 0.3

    var isGliding: Bool { link != nil }

    func startDragging() {
        stopGliding()
        isDragging = true
        target = nil
    }

    func drag(to position: Double) { self.position = position }

    func stopDragging() { isDragging = false }

    func move(to limit: Int, animated: Bool = true) {
        let end = Double(limit)
        guard !isDragging, target != end else { return }
        target = end
        stopGliding()
        let screen = NSApplication.shared.keyWindow?.screen ?? NSScreen.main
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, isPlaced, position != end, let screen, !reduceMotion else {
            isPlaced = true
            position = end
            return
        }
        start = position
        let link = screen.displayLink(target: self, selector: #selector(advance))
        link.add(to: .main, forMode: .common)
        self.link = link
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, self.link === link { self.finish() }
        }
    }

    private func finish() {
        if let target { position = target }
        stopGliding()
    }

    @objc private func advance(_ link: CADisplayLink) {
        guard let end = target else { return stopGliding() }
        // Time starts at the first frame, so a slow redraw before it can't skip part of the glide.
        let first = began ?? link.timestamp
        began = first
        let t = min(1, (link.targetTimestamp - first) / Self.duration)
        position = start + (end - start) * t
        if t >= 1 { finish() }
    }

    private func stopGliding() {
        link?.invalidate()
        link = nil
        began = nil
    }

    func settle() async {
        while isGliding { try? await Task.sleep(for: .milliseconds(20)) }
    }
}

struct ChargeLimitSection: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var slider: LimitSlider
    let current: Int

    var body: some View {
        let choices = monitor.limitChoices
        let shown = monitor.draggedLimit ?? current
        let marks = choices.first == ChargeLimit.lowest ? Array(stride(from: 0, through: 100, by: 20)) : choices
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Charge Limit").menuHeading()
                Spacer()
                if monitor.limitsLocked { PasswordNote("Password once for under 80%") }
            }
            Text(caption(shown)).font(.caption).foregroundStyle(.secondary)
            Slider(value: Binding(get: { slider.position }, set: { monitor.dragLimit(to: $0) }),
                   in: Double(marks[0])...Double(marks[marks.count - 1])) {
                Text("Charge Limit")
            } onEditingChanged: { monitor.editingLimit($0) }
                .labelsHidden()
                .accessibilityValue("\(shown)%")
                .accessibilityAdjustableAction { monitor.stepLimit(by: $0 == .increment ? 1 : -1) }
                .padding(.top, 4)
            scale(marks, shown: shown)
        }
    }

    private func scale(_ marks: [Int], shown: Int) -> some View {
        GeometryReader { space in
            let step = (space.size.width - 20) / Double(marks.count - 1)
            ForEach(Array(marks.enumerated()), id: \.element) { index, limit in
                let isFirst = index == 0, isLast = index == marks.count - 1
                let x = 10 + Double(index) * step
                Circle().fill(.secondary).frame(width: 2, height: 2)
                    .offset(x: x - 1).opacity(limit == shown ? 0 : 0.7)
                Text("\(limit)%")
                    .font(.caption)
                    .foregroundStyle(limit == shown ? Color.primary : Color.secondary)
                    .frame(width: 40, alignment: isFirst ? .leading : isLast ? .trailing : .center)
                    .offset(x: isFirst ? 0 : isLast ? space.size.width - 40 : x - 20, y: 5)
            }
        }
        .frame(height: 19)
        .accessibilityHidden(true)
    }

    private func caption(_ shown: Int) -> String {
        if shown < 20 { return "Only \(shown)% will be left when you unplug." }
        if shown < 100 {
            let isAbove = monitor.reading?.percent.map { $0 > shown } ?? false
            return isAbove ? "While plugged in, your Mac will drain to \(shown)% limit." : "Your Mac will charge to \(shown)% limit."
        }
        if monitor.chargingToFull, let saved = monitor.limit {
            return "Charging to full this time. Your saved limit is \(saved)%."
        }
        return "Your Mac will charge to full."
    }
}
