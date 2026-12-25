import SwiftUI

struct IconState: Equatable {
    var percent: Int?
    var pluggedIn = false
    var lowPower = false

    enum Tint { case automatic, yellow, red }
    var tint: Tint {
        if lowPower { return .yellow }
        if let percent, percent <= 20, !pluggedIn { return .red }
        return .automatic
    }

    var description: String {
        let level = percent.map { "Battery \($0)%" } ?? "Battery level unknown"
        return level + (pluggedIn ? ", plugged in" : "") + (lowPower ? ", Low Power Mode" : "")
    }

    struct Style {
        var body = NSRect(x: 0, y: 1, width: 23, height: 12)
        var emptyAlpha = 0.5
        var tipAlpha = 0.6
        var textAlpha = 0.1
        var fontSize = 10.25
        var baseline = 3.5
        var kerning = -0.45
        var boltSize = 6.5
        var boltGap = -1.24
        var boltDrop = -0.5
        var boltShift = 0.95
    }

    func image(style: Style = Style(), gap: CGFloat = 0) -> NSImage {
        let color: NSColor = tint == .yellow ? .systemYellow : tint == .red ? .systemRed : .black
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
        context.setFillColor(color.withAlphaComponent(style.emptyAlpha).cgColor)
        context.fill(NSRect(x: body.minX + filled, y: body.minY, width: body.width - filled, height: body.height))
        context.restoreGState()

        context.saveGState()
        let tip = NSRect(x: body.maxX + 1, y: body.midY - 2, width: 1.5, height: 4), radius = 2.08
        context.clip(to: tip)
        context.setFillColor(color.withAlphaComponent(style.tipAlpha).cgColor)
        context.fillEllipse(in: NSRect(x: tip.maxX - radius * 2, y: body.midY - radius, width: radius * 2, height: radius * 2))
        context.restoreGState()

        let small = percent == 100 && pluggedIn
        let text = NSAttributedString(string: percent.map(String.init) ?? "–", attributes: [
            .font: NSFont.systemFont(ofSize: small ? 8.5 : style.fontSize, weight: .semibold),
            .kern: style.kerning,
            .foregroundColor: NSColor.black,
        ])
        let line = CTLineCreateWithAttributedString(text)
        let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil) - style.kerning
        let bolt = pluggedIn ? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: small ? style.boltSize - 1 : style.boltSize, weight: .heavy)) : nil
        let boltSize = bolt?.size ?? .zero
        let x = bolt == nil ? body.midX - 0.05 - textWidth / 2
            : body.midX + (small ? 0 : style.boltShift) - (textWidth + style.boltGap + boltSize.width) / 2

        context.setBlendMode(.destinationOut)
        context.setAlpha(1 - style.textAlpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setBlendMode(.normal)
        context.textPosition = CGPoint(x: x, y: small ? style.baseline + 0.7 : style.baseline)
        CTLineDraw(line, context)
        bolt?.draw(in: NSRect(x: x + textWidth + style.boltGap, y: body.midY - boltSize.height / 2 - style.boltDrop,
                              width: boltSize.width, height: boltSize.height))
        context.endTransparencyLayer()
    }
}
