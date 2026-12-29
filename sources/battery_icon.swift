import SwiftUI

struct IconState: Equatable {
    var percent: Int?
    var plugged_in = false
    var low_power = false

    enum Tint { case automatic, yellow, red }
    var tint: Tint {
        if low_power {
            return .yellow
        }
        if let percent, percent <= 20, !plugged_in {
            return .red
        }
        return .automatic
    }

    var description: String {
        let level = percent.map { "Battery \($0)%" } ?? "Battery level unknown"
        return level + (plugged_in ? ", plugged in" : "") + (low_power ? ", Low Power Mode" : "")
    }

    struct Style {
        var body = NSRect(x: 0, y: 1, width: 23, height: 12)
        var empty_alpha = 0.5
        var tip_alpha = 0.6
        var text_alpha = 0.1
        var font_size = 10.25
        var baseline = 3.5
        var kerning = -0.45
        var bolt_size = 6.5
        var bolt_gap = -1.24
        var bolt_drop = -0.5
        var bolt_shift = 0.95
    }

    func image(style: Style = Style(), gap: CGFloat = 0) -> NSImage {
        let color: NSColor =
            switch tint {
            case .yellow: .systemYellow
            case .red: .systemRed
            case .automatic: .black
            }
        let image = NSImage(size: NSSize(width: 25.5 + gap, height: 14), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context, color: color, style: style)
            return true
        }
        image.isTemplate = tint == .automatic
        image.accessibilityDescription = description
        return image
    }

    private func draw(in context: CGContext, color: NSColor, style: Style) {
        let body = style.body
        context.saveGState()
        context.addPath(RoundedRectangle(cornerRadius: 4, style: .circular).path(in: body).cgPath)
        context.clip()
        let level = CGFloat(min(100, max(0, percent ?? 0))) / 100
        let filled = (body.width * level * 2).rounded(.up) / 2
        context.setFillColor(color.cgColor)
        context.fill(NSRect(x: body.minX, y: body.minY, width: filled, height: body.height))
        context.setFillColor(color.withAlphaComponent(style.empty_alpha).cgColor)
        context.fill(
            NSRect(x: body.minX + filled, y: body.minY, width: body.width - filled, height: body.height)
        )
        context.restoreGState()

        context.saveGState()
        let tip = NSRect(x: body.maxX + 1, y: body.midY - 2, width: 1.5, height: 4)
        let radius = 2.08
        context.clip(to: tip)
        context.setFillColor(color.withAlphaComponent(style.tip_alpha).cgColor)
        context.fillEllipse(
            in: NSRect(x: tip.maxX - radius * 2, y: body.midY - radius, width: radius * 2, height: radius * 2)
        )
        context.restoreGState()

        let is_small = percent == 100 && plugged_in
        let text = NSAttributedString(
            string: percent.map(String.init) ?? "–",
            attributes: [
                .font: NSFont.systemFont(ofSize: is_small ? 8.5 : style.font_size, weight: .semibold),
                .kern: style.kerning,
                .foregroundColor: NSColor.black,
            ]
        )
        let line = CTLineCreateWithAttributedString(text)
        let text_width = CTLineGetTypographicBounds(line, nil, nil, nil) - style.kerning
        let bolt = plugged_in ? boltImage(size: is_small ? style.bolt_size - 1 : style.bolt_size) : nil
        let bolt_size = bolt?.size ?? .zero
        var x = body.midX - 0.05 - text_width / 2
        if bolt != nil {
            let shift = is_small ? 0 : style.bolt_shift
            x = body.midX + shift - (text_width + style.bolt_gap + bolt_size.width) / 2
        }

        context.setBlendMode(.destinationOut)
        context.setAlpha(1 - style.text_alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setBlendMode(.normal)
        context.textPosition = CGPoint(x: x, y: is_small ? style.baseline + 0.7 : style.baseline)
        CTLineDraw(line, context)
        bolt?.draw(
            in: NSRect(
                x: x + text_width + style.bolt_gap,
                y: body.midY - bolt_size.height / 2 - style.bolt_drop,
                width: bolt_size.width,
                height: bolt_size.height
            )
        )
        context.endTransparencyLayer()
    }
    private func boltImage(size: Double) -> NSImage? {
        NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .heavy))
    }
}
