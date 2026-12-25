import SwiftUI
import IOKit.pwr_mgt

final class Caffeinate {
    private var assertion: IOPMAssertionID?

    var isOn: Bool { assertion != nil }

    func set(_ on: Bool) -> Bool {
        if let assertion {
            guard !on else { return true }
            guard IOPMAssertionRelease(assertion) == kIOReturnSuccess else { return false }
            self.assertion = nil
        } else if on {
            var id = IOPMAssertionID(0)
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                              IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "Battery+ Caffeinate" as CFString, &id) == kIOReturnSuccess else { return false }
            assertion = id
        }
        return true
    }
}

struct CaffeinateButton: View {
    @ObservedObject var monitor: Monitor
    @StateObject private var hover = Hover()

    @MainActor
    final class Hover: ObservableObject {
        @Published private(set) var overButton = false
        @Published private(set) var showsExplanation = false
        private var overCard = false
        private var change: Task<Void, Never>?

        func button(_ hovering: Bool) {
            overButton = hovering
            update()
        }

        func card(_ hovering: Bool) {
            overCard = hovering
            update()
        }

        func reset() {
            change?.cancel()
            overButton = false
            overCard = false
            showsExplanation = false
        }

        private func update() {
            change?.cancel()
            let show = overButton || overCard
            guard show != showsExplanation else { return }
            change = Task { [weak self] in
                try? await Task.sleep(for: .seconds(show ? 0.7 : 0.2))
                if !Task.isCancelled { self?.showsExplanation = show }
            }
        }
    }

    private static let explanation = """
        Stops your Mac from sleeping when you leave it alone. The display can still turn off, but apps, downloads and music keep running.

        Closing the lid or choosing Sleep still puts it to sleep. Quitting Battery+ turns this off.
        """

    var body: some View {
        let isOn = monitor.caffeinated
        Button { monitor.toggleCaffeinate() } label: {
            Image(systemName: isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 12))
                .foregroundStyle(isOn ? Color.black : Color.secondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(isOn ? Color.orange : Color.secondary.opacity(hover.overButton ? 0.35 : 0.2)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover.button($0) }
        .onDisappear { hover.reset() }
        .accessibilityLabel("Caffeinate")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityHint(Self.explanation)
        .overlay(alignment: .topTrailing) {
            if hover.showsExplanation {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Caffeinate: \(isOn ? "On" : "Off")").fontWeight(.semibold)
                    Text(Self.explanation).foregroundStyle(.secondary)
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(width: 250, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.2)))
                .onTapGesture {}    // keeps clicks from reaching the rows underneath
                .onHover { hover.card($0) }
                .offset(y: 32)
                .accessibilityHidden(true)
            }
        }
    }
}
