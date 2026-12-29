import SwiftUI

@MainActor
final class LimitSlider: NSObject, ObservableObject {
    @Published private(set) var position = 0.0
    private(set) var is_dragging = false
    private var target: Double?
    private var is_placed = false
    private var link: CADisplayLink?
    private var start = 0.0
    private var began: CFTimeInterval?
    private static let duration = 0.3

    var is_gliding: Bool { link != nil }

    func startDragging() {
        stopGliding()
        is_dragging = true
        target = nil
    }

    func drag(to position: Double) {
        self.position = position
    }

    func stopDragging() {
        is_dragging = false
    }

    func move(to limit: Int, animated: Bool = true) {
        let end = Double(limit)
        guard !is_dragging, target != end else { return }
        target = end
        stopGliding()
        let screen = NSApplication.shared.keyWindow?.screen ?? NSScreen.main
        let reduce_motion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, is_placed, position != end, let screen, !reduce_motion else {
            is_placed = true
            position = end
            return
        }
        start = position
        let link = screen.displayLink(target: self, selector: #selector(advance))
        link.add(to: .main, forMode: .common)
        self.link = link
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, self.link === link {
                self.finish()
            }
        }
    }

    private func finish() {
        if let target {
            position = target
        }
        stopGliding()
    }

    @objc private func advance(_ link: CADisplayLink) {
        guard let end = target else { return stopGliding() }
        // Time starts at the first frame, so a slow redraw before it can't skip part of the glide.
        let first = began ?? link.timestamp
        began = first
        let t = min(1, (link.targetTimestamp - first) / Self.duration)
        position = start + (end - start) * t
        if t >= 1 {
            finish()
        }
    }

    private func stopGliding() {
        link?.invalidate()
        link = nil
        began = nil
    }

    func settle() async {
        while is_gliding {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

struct ChargeLimitSection: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var slider: LimitSlider
    let current: Int
    @StateObject private var hover = ExplanationHover(delay: 0.2)

    private static let explanation = """
        Batteries wear out faster when they stay full. Stopping at about 80% helps yours last for more years.

        It's best if your Mac is plugged in most of the day, like at a desk or with an external monitor.

        Mostly on battery? Leave it at 100%.
        """

    var body: some View {
        let choices = monitor.limit_choices
        let shown = monitor.dragged_limit ?? current
        let marks =
            choices.first == ChargeLimit.lowest ? Array(stride(from: 0, through: 100, by: 20)) : choices
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Charge Limit").menuHeading()
                Button {
                    hover.showNow()
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(hover.over_button ? Color.primary : Color.secondary)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hover.button($0) }
                .accessibilityLabel("Why set a charge limit?")
                .accessibilityHint(Self.explanation)
                Spacer()
                if monitor.limits_locked {
                    PasswordNote("Password once for under 80%")
                }
            }
            Text(caption(shown)).font(.caption).foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { slider.position }, set: { monitor.dragLimit(to: $0) }),
                in: Double(marks[0])...Double(marks[marks.count - 1])
            ) {
                Text("Charge Limit")
            } onEditingChanged: {
                monitor.editingLimit($0)
            }
            .labelsHidden()
            .accessibilityValue("\(shown)%")
            .accessibilityAdjustableAction { monitor.stepLimit(by: $0 == .increment ? 1 : -1) }
            .padding(.top, 4)
            scale(marks, shown: shown)
        }
        // Opens upwards, because this is the last thing in the menu.
        .overlay(alignment: .topLeading) {
            Color.clear.frame(width: 250, height: 0).overlay(alignment: .bottomLeading) {
                if hover.shows_explanation {
                    ExplanationCard(title: "Why set a limit?", text: Self.explanation, hover: hover).padding(
                        .bottom,
                        4
                    )
                }
            }
        }
        .onDisappear { hover.reset() }
    }

    private func scale(_ marks: [Int], shown: Int) -> some View {
        GeometryReader { space in
            let step = (space.size.width - 20) / Double(marks.count - 1)
            ForEach(Array(marks.enumerated()), id: \.element) { index, limit in
                let is_first = index == 0
                let is_last = index == marks.count - 1
                let x = 10 + Double(index) * step
                Circle().fill(.secondary).frame(width: 2, height: 2)
                    .offset(x: x - 1).opacity(limit == shown ? 0 : 0.7)
                Text("\(limit)%")
                    .font(.caption)
                    .foregroundStyle(limit == shown ? Color.primary : Color.secondary)
                    .frame(width: 40, alignment: is_first ? .leading : is_last ? .trailing : .center)
                    .offset(x: is_first ? 0 : is_last ? space.size.width - 40 : x - 20, y: 5)
            }
        }
        .frame(height: 19)
        .accessibilityHidden(true)
    }

    private func caption(_ shown: Int) -> String {
        if shown < 20 {
            return "Only \(shown)% will be left when you unplug."
        }
        if shown < 100 {
            let is_above = monitor.reading?.percent.map { $0 > shown } ?? false
            return is_above
                ? "While plugged in, your Mac will drain to \(shown)% limit."
                : "Your Mac will charge to \(shown)% limit."
        }
        if monitor.charging_to_full, let saved = monitor.limit {
            return "Charging to full this time. Your saved limit is \(saved)%."
        }
        return "Your Mac will charge to full."
    }
}
