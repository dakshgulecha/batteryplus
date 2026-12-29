import SwiftUI

struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuRow(label: configuration.label, pressed: configuration.isPressed)
    }

    // An observable object because @State needs the full Xcode to build.
    private final class Hover: ObservableObject {
        @Published var active = false
    }

    private struct MenuRow<Label: View>: View {
        let label: Label
        let pressed: Bool
        @StateObject private var hover = Hover()
        @Environment(\.isEnabled) private var is_enabled

        var body: some View {
            label
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(opacity)))
                .contentShape(Rectangle())
                .onHover { hover.active = $0 }
                .animation(.easeOut(duration: 0.1), value: hover.active)
        }

        private var opacity: Double {
            guard is_enabled else { return 0 }
            return pressed ? 0.2 : hover.active ? 0.1 : 0
        }
    }
}

extension View {
    // Trims the extra space outside the button. Inside it, the edges light up but can't be clicked.
    func menuRow() -> some View {
        buttonStyle(MenuRowStyle()).padding(.horizontal, -8).padding(.vertical, -3)
    }
}

extension Text {
    func menuHeading() -> some View {
        font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
    }
}

extension View {
    func menuNote() -> some View {
        font(.caption).foregroundStyle(.secondary)
    }
}

struct MenuButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .menuRow()
    }
}

// Shown until the password has been entered once, so the setup window isn't a surprise.
struct PasswordNote: View {
    let text: String
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill").imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .menuNote()
    }
}
