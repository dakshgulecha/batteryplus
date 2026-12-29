import SwiftUI

// Shows a card while the pointer is over a button, or over the card itself.
@MainActor
final class ExplanationHover: ObservableObject {
    @Published private(set) var over_button = false
    @Published private(set) var shows_explanation = false
    private let delay: Double
    private var over_card = false
    private var change: Task<Void, Never>?

    init(delay: Double) {
        self.delay = delay
    }

    func button(_ hovering: Bool) {
        over_button = hovering
        update()
    }

    func card(_ hovering: Bool) {
        over_card = hovering
        update()
    }

    func showNow() {
        change?.cancel()
        shows_explanation = true
    }

    func reset() {
        change?.cancel()
        over_button = false
        over_card = false
        shows_explanation = false
    }

    private func update() {
        change?.cancel()
        let show = over_button || over_card
        guard show != shows_explanation else { return }
        change = Task { [weak self, delay] in
            try? await Task.sleep(for: .seconds(show ? delay : 0.2))
            if !Task.isCancelled {
                self?.shows_explanation = show
            }
        }
    }
}

struct ExplanationCard: View {
    let title: String
    let text: String
    let hover: ExplanationHover

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold)
            Text(text).foregroundStyle(.secondary)
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(width: 250, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.2)))
        .onTapGesture {}  // keeps clicks from reaching the rows underneath
        .onHover { hover.card($0) }
        .accessibilityHidden(true)
    }
}
