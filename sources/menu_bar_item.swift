import SwiftUI

@MainActor
final class MenuBarItem: ObservableObject {
    @Published private(set) var icon = IconState()
    @Published private(set) var text = ""
    // What VoiceOver reads for the battery.
    // The spaces in the menu bar say nothing, so this includes the text.
    @Published private(set) var spoken = ""
    private(set) var labels = MenuBarLabels()
    // Battery+ draws the text itself once it has found its place in the menu bar.
    // Spaces keep the room for it.
    var is_drawn = false {
        didSet {
            if is_drawn != oldValue {
                show()
            }
        }
    }
    var changed: () -> Void = {}
    @Published var is_hand_drawn = UserDefaults.standard.bool(forKey: "handDrawnIcon")

    func update(_ reading: BatteryReading?, showing chosen: Set<MenuBarExtraItem>, limit: Int?) {
        let new = IconState(
            percent: reading?.percent,
            plugged_in: reading?.plugged_in ?? false,
            low_power: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        if new != icon {
            icon = new
        }
        labels = MenuBarExtraItem.labels(for: chosen, reading, limit: limit)
        show()
    }

    private static func width(_ text: String) -> Double {
        NSAttributedString(string: text, attributes: [.font: NSFont.menuBarFont(ofSize: 0)]).size().width
    }

    private func show() {
        var new_text = labels.text
        var new_spoken = icon.description
        if is_drawn, !labels.parts.isEmpty {
            new_text = Blank.text(width: MenuBarSpacing.width(labels.parts), measure: Self.width) + Blank.end
            new_spoken = ([icon.description] + labels.parts).joined(separator: ", ")
        }
        if new_text != text {
            text = new_text
        }
        if new_spoken != spoken {
            spoken = new_spoken
        }
        changed()
    }
}

struct MenuBarLabel: View {
    @ObservedObject var item: MenuBarItem
    static let gap: CGFloat = 6

    private var icon: NSImage {
        let icon = item.icon.image(hand_drawn: item.is_hand_drawn, gap: item.text.isEmpty ? 0 : Self.gap)
        icon.accessibilityDescription = item.spoken
        return icon
    }

    var body: some View {
        HStack {
            Image(nsImage: icon)
            if !item.text.isEmpty {
                Text(item.text).monospacedDigit()
            }
        }
    }
}
