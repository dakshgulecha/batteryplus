import AppKit

extension IconState {
    func image(hand_drawn: Bool, gap: CGFloat = 0) -> NSImage {
        hand_drawn ? handDrawnImage(gap: gap) : image(gap: gap)
    }

    // Drawn in color, so macOS can't recolor it. It has to be redrawn when the menu bar turns light or dark.
    private func handDrawnImage(gap: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 31 + gap, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let is_dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            drawByHand(in: context, is_dark: is_dark)
            return true
        }
        image.cacheMode = .never
        image.accessibilityDescription = description
        return image
    }

    private func crayon(is_dark: Bool) -> CGColor {
        switch tint {
        case .automatic:
            return is_dark
                ? CGColor(srgbRed: 0.65, green: 0.36, blue: 0.8, alpha: 1)
                : CGColor(srgbRed: 0.76, green: 0.52, blue: 0.87, alpha: 1)
        case .yellow:
            return is_dark
                ? CGColor(srgbRed: 0.72, green: 0.52, blue: 0.05, alpha: 1)
                : CGColor(srgbRed: 0.98, green: 0.78, blue: 0.24, alpha: 1)
        case .red:
            return is_dark
                ? CGColor(srgbRed: 0.82, green: 0.24, blue: 0.27, alpha: 1)
                : CGColor(srgbRed: 0.96, green: 0.49, blue: 0.5, alpha: 1)
        }
    }

    private func drawByHand(in context: CGContext, is_dark: Bool) {
        let ink = CGColor(gray: is_dark ? 1 : 0.08, alpha: 1)
        let body = Pen.path(Pen.battery)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        context.saveGState()
        context.addPath(body)
        context.clip()
        let level = CGFloat(min(100, max(0, percent ?? 0))) / 100
        let edge = 1.5 + 25.4 * level
        context.move(to: CGPoint(x: -4, y: -2))
        // An uneven edge, as if colored in by hand.
        let edge_points = [
            (edge + 1, -2.0), (edge + 0.6, 6), (edge + 1.2, 7.5), (edge - 0.6, 13), (edge - 1.2, 20),
            (-4, 20),
        ]
        for (x, y) in edge_points {
            context.addLine(to: CGPoint(x: x, y: y))
        }
        context.closePath()
        context.clip()
        context.setStrokeColor(crayon(is_dark: is_dark))
        context.setLineWidth(1.9)
        for step in 0..<15 where level > 0 {
            let x = -6 + CGFloat(step) * 2.4
            context.move(to: CGPoint(x: x, y: 17.5))
            context.addLine(to: CGPoint(x: x + 5.5, y: 1))
        }
        context.strokePath()
        context.restoreGState()

        let number = numberPath(center: body.boundingBox.midX)
        // A thin gap around the number, so the crayon doesn't run into it.
        context.saveGState()
        context.setBlendMode(.destinationOut)
        context.setStrokeColor(.black)
        context.setLineWidth(3.6)
        context.addPath(number.digits)
        context.addPath(number.bolt)
        context.strokePath()
        context.restoreGState()

        context.setStrokeColor(ink)
        context.setFillColor(ink)
        context.setLineWidth(1.5)
        context.addPath(number.digits)
        context.strokePath()
        context.addPath(number.bolt)
        context.fillPath()
        context.setLineWidth(1.4)
        context.addPath(body)
        context.addPath(Pen.path(Pen.tip))
        context.strokePath()
    }

    private func numberPath(center: CGFloat) -> (digits: CGPath, bolt: CGPath) {
        let characters = percent.map(String.init) ?? "–"
        let is_full = characters.count == 3
        let scale: CGFloat = is_full ? (plugged_in ? 0.55 : 0.64) : 0.68
        let gap: CGFloat = 1.6
        let bolt_width: CGFloat = plugged_in ? 5.4 : 0
        let widths = characters.map { (Pen.digits[$0]?.width ?? 8) * scale }
        let total = widths.reduce(0, +) + gap * scale * CGFloat(widths.count - 1) + bolt_width
        var x = center - total / 2
        let digits = CGMutablePath()
        let top = 9.3 - 7 * scale
        for (character, width) in zip(characters, widths) {
            let drawing = Pen.path(Pen.digits[character]?.drawing ?? "M1 7H7")
            digits.addPath(
                drawing,
                transform: CGAffineTransform(translationX: x, y: top).scaledBy(x: scale, y: scale)
            )
            x += width + gap * scale
        }
        let bolt = CGMutablePath()
        if plugged_in {
            bolt.addPath(
                Pen.path(Pen.bolt),
                transform: CGAffineTransform(translationX: x - 0.7, y: 5.1).scaledBy(x: 0.82, y: 0.82)
            )
        }
        return (digits, bolt)
    }
}

private enum Pen {
    // swift-format-ignore
    static let battery = "M6 2.2C11 1.6 18 2.6 22.6 2C26 1.8 27.2 3.4 26.9 6C27.3 9 26.5 12 26.9 13.5C26.5 16.2 24.5 16.6 21.8 16.3C16.5 17 11 15.9 6 16.5C3 16.6 1.5 15.1 1.7 12.2C1.2 9.2 1.9 7.2 1.5 5.2C1.7 2.9 3.5 2.2 6 2.2Z"
    static let tip = "M28.7 6.6C30.3 7.2 30.3 11.2 28.7 11.9"
    // swift-format-ignore
    static let bolt = "M4 0C2.7 1.7 1.3 3.4 0 5.2C.9 5.4 1.6 5.2 2.3 5.3C1.9 6.9 1.3 8.4 .8 10C2.7 8.2 4.2 6.3 5.6 4.2C4.7 4 4 4.3 3.2 4.1C3.4 2.7 3.9 1.4 4 0Z"

    // Each digit sits in a box 14 tall.
    // swift-format-ignore
    static let digits: [Character: (width: CGFloat, drawing: String)] = [
        "0": (9.6, "M5 .5C1.5 .5 .8 4 .8 7.2C.8 11 2.2 13.6 5 13.5C8 13.4 9.2 10.5 9.1 6.8C9 3 7.8 .6 5 .5Z"),
        "1": (5.6, "M1.2 3.2L4 .8C3.9 5 4 9 3.8 13.4"),
        "2": (9.4, "M1.2 3.4C1.6 1 4 .2 6 .9C8.6 1.8 8.4 4.8 6.8 7C5.2 9.2 2.8 11 1 13.1C3.6 12.8 6.4 12.9 9 13"),
        "3": (9.2, "M1.4 1.2C4 .4 8 .4 8.2 3.2C8.3 5.6 5.6 6.4 3.6 6.5C6.4 6.4 9 7.4 8.9 10C8.8 13.2 4.4 14 1.2 12.4"),
        "4": (9.8, "M6.6 .6C4.8 3.6 2.8 6.4 .8 9.2C3.6 9 6.6 9.1 9.6 9M7 5.4C7 8 6.9 10.8 6.8 13.5"),
        "5": (9.0, "M8.4 .9C6.2 .8 4.2 .9 2.2 1C2 2.8 1.8 4.4 1.6 6.2C4 5 8.6 5.2 8.7 9C8.8 12.8 4.4 14.2 1.2 12.4"),
        "6": (9.2, "M7.4 .8C4 2 1 5.6 1 9.4C1 12.4 2.8 13.6 5 13.5C7.6 13.4 9 11.6 8.8 9.6C8.6 7.4 6.4 6.4 4.4 6.9C2.8 7.3 1.4 8.4 1.1 9.8"),
        "7": (8.8, "M1 1.2C3.6 1 6.4 1 9 .9C7 4.6 5 8.8 3.6 13.4"),
        "8": (9.2, "M7.8 2.6C7 .4 2.2 .2 2 3.2C1.9 6 8.6 6.8 8.7 10.2C8.8 13.4 5.6 13.7 4.4 13.5C1.8 13.2 .6 11 1.6 9.2C2.8 7 7.4 5.8 7.8 2.6Z"),
        "9": (9.0, "M8.4 4.4C7.8 1.2 5 .4 3 1.2C.6 2.4 .6 6.4 3 7.3C5.6 8.2 8 6.6 8.4 4.4C8.6 7.6 8 10.8 6.6 13.4"),
    ]

    // Reads the few SVG path commands used here: M, L, H, C and Z.
    static func path(_ drawing: String) -> CGPath {
        let path = CGMutablePath()
        let scanner = Scanner(string: drawing)
        func number() -> CGFloat {
            CGFloat(scanner.scanDouble() ?? 0)
        }
        func point() -> CGPoint {
            let x = number()
            return CGPoint(x: x, y: number())
        }
        while let command = scanner.scanCharacter() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "H": path.addLine(to: CGPoint(x: number(), y: path.currentPoint.y))
            case "C":
                let first = point()
                let second = point()
                path.addCurve(to: point(), control1: first, control2: second)
            case "Z": path.closeSubpath()
            default: break
            }
        }
        return path
    }
}
