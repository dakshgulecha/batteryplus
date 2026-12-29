import SwiftUI

struct SettingsPage: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        back_button
        Divider()
        VStack(alignment: .leading, spacing: 6) {
            Text("Show in Menu Bar").menuHeading()
            ForEach(MenuBarExtraItem.allCases, content: itemChoice)
        }
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            Text("Battery Icon").menuHeading()
            HStack(spacing: 8) {
                iconChoice("Clean", hand_drawn: false)
                iconChoice("Hand-drawn", hand_drawn: true)
            }
        }
        Divider()
        MenuButton("macOS Battery Settings…") { monitor.openSettings() }
    }

    private var back_button: some View {
        Button {
            monitor.show_settings = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").menuNote()
                Text("Settings").menuHeading()
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .menuRow()
        .accessibilityLabel("Back to the menu")
    }

    private func itemChoice(_ item: MenuBarExtraItem) -> some View {
        let is_on = monitor.menu_bar_items.contains(item)
        return Button {
            monitor.menu_bar_items.formSymmetricDifference([item])
        } label: {
            HStack {
                Text(item.title)
                Spacer()
                Image(systemName: "checkmark").fontWeight(.semibold).opacity(is_on ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .menuRow()
        .accessibilityAddTraits(is_on ? .isSelected : [])
    }

    private func iconChoice(_ title: String, hand_drawn: Bool) -> some View {
        let is_chosen = monitor.hand_drawn_icon == hand_drawn
        let border = RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.primary.opacity(is_chosen ? 0.7 : 0.15), lineWidth: is_chosen ? 1.5 : 1)

        return Button {
            monitor.hand_drawn_icon = hand_drawn
        } label: {
            VStack(spacing: 7) {
                Image(nsImage: monitor.menu_bar.icon.image(hand_drawn: hand_drawn)).frame(height: 18)
                Text(title).foregroundStyle(is_chosen ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(border)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) battery icon")
        .accessibilityAddTraits(is_chosen ? .isSelected : [])
    }
}
