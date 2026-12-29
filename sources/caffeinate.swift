import IOKit.pwr_mgt
import SwiftUI

final class Caffeinate {
    private var assertion: IOPMAssertionID?

    var is_on: Bool { assertion != nil }

    func set(_ on: Bool) -> Bool {
        if let assertion {
            guard !on else { return true }
            guard IOPMAssertionRelease(assertion) == kIOReturnSuccess else { return false }
            self.assertion = nil
        } else if on {
            var id = IOPMAssertionID(0)
            guard
                IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Battery+ Caffeinate" as CFString,
                    &id
                ) == kIOReturnSuccess
            else { return false }
            assertion = id
        }
        return true
    }
}

struct CaffeinateButton: View {
    @ObservedObject var monitor: Monitor
    @StateObject private var hover = ExplanationHover(delay: 0.7)

    private static let explanation = """
        Stops your Mac from sleeping when you leave it alone. The display can still turn off, but apps, downloads and music keep running.

        Closing the lid or choosing Sleep still puts it to sleep. Quitting Battery+ turns this off.
        """

    var body: some View {
        let is_on = monitor.caffeinated
        Button {
            monitor.toggleCaffeinate()
        } label: {
            Image(systemName: is_on ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 12))
                .foregroundStyle(is_on ? Color.black : Color.secondary)
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(
                        is_on ? Color.orange : Color.secondary.opacity(hover.over_button ? 0.35 : 0.2)
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover.button($0) }
        .onDisappear { hover.reset() }
        .accessibilityLabel("Caffeinate")
        .accessibilityValue(is_on ? "On" : "Off")
        .accessibilityHint(Self.explanation)
        .overlay(alignment: .topTrailing) {
            if hover.shows_explanation {
                ExplanationCard(
                    title: "Caffeinate: \(is_on ? "On" : "Off")",
                    text: Self.explanation,
                    hover: hover
                )
                .offset(y: 32)
            }
        }
    }
}
