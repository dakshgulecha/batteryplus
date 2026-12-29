import AppKit

enum MenuBarExtraItem: String, CaseIterable, Identifiable {
    case watts, time, emptyTime, temperature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watts: return "Watts"
        case .time: return "Time Left"
        case .emptyTime: return "When It Runs Out"
        case .temperature: return "Temperature"
        }
    }

    func text(_ reading: BatteryReading, limit: Int?) -> String? {
        switch self {
        case .watts:
            let is_charging = reading.plugged_in && reading.state != .draining
            let watts = is_charging ? reading.drawn_watts : reading.battery_watts.map(abs)
            return watts.map { formatWatts($0, digits: 0) }
        case .time:
            if reading.is_on_battery {
                return reading.minutes_to_empty.map(formatCountdown) ?? "–:––"
            }
            let minutes =
                reading.minutesUntilDrained(limit: limit) ?? reading.minutesUntilCharged(limit: limit)
            return minutes.map(formatCountdown)
        case .emptyTime:
            guard reading.is_on_battery else { return nil }
            return "until " + (reading.emptyTime().map(formatClock) ?? "–:––")
        case .temperature:
            return reading.celsius.map { formatTemperature($0, unit: false) }
        }
    }

    static func labels(for chosen: Set<MenuBarExtraItem>, _ reading: BatteryReading?, limit: Int?)
        -> MenuBarLabels
    {
        guard let reading else { return MenuBarLabels() }
        var labels = MenuBarLabels()
        for item in allCases where chosen.contains(item) {
            guard let text = item.text(reading, limit: limit) else { continue }
            if !chosen.isSuperset(of: [.time, .emptyTime]), let other = item.other(reading, limit: limit) {
                labels.swap = .init(index: labels.parts.count, other: other)
            }
            labels.parts.append(text)
        }
        return labels
    }

    // Kept short, because it has to fit where the time is.
    private func other(_ reading: BatteryReading, limit: Int?) -> String? {
        switch self {
        case .time: return (reading.emptyTime() ?? reading.finishTime(limit: limit)).map(formatShortClock)
        case .emptyTime: return reading.minutes_to_empty.map { formatCountdown($0) + " left" }
        case .watts, .temperature: return nil
        }
    }

    static var saved: Set<MenuBarExtraItem> {
        get {
            let names = UserDefaults.standard.stringArray(forKey: "menuBarItems") ?? []
            return Set(names.compactMap(MenuBarExtraItem.init))
        }
        set { UserDefaults.standard.set(newValue.map(\.rawValue).sorted(), forKey: "menuBarItems") }
    }
}

// The texts beside the battery, and what hovering over the time shows in its place.
struct MenuBarLabels: Equatable {
    struct Swap: Equatable {
        var index: Int
        var other: String
    }

    var parts: [String] = []
    var swap: Swap?

    var text: String { parts.joined(separator: "  ") }
}

// Puts the same space before, between and after the labels.
enum MenuBarSpacing {
    static let gap = 15.5
    // From the battery to where the button's text starts, and from where that ends to the next icon.
    static let before = 8.0
    static let after = 21.0

    // Where the visible part of a text starts, and how wide it is.
    // Narrow digits like 1 have more space around them.
    static func ink(_ text: String) -> (start: Double, width: Double) {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: NSFont.menuBarFont(ofSize: 0)])
        )
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return (bounds.minX, bounds.width)
    }

    // Room for the widest digits, so nothing else moves when a digit changes.
    // macOS rounds the width up to whole points, so this stays in the middle of one.
    static func width(_ parts: [String]) -> Double {
        let widest_parts = parts.map { part in String(part.map { $0.isNumber || $0 == "–" ? "0" : $0 }) }
        let widest = widest_parts.map { ink($0).width }.reduce(0, +)
        return (widest + gap * Double(parts.count + 1) - before - after).rounded(.up) - 0.5
    }

    // Where the visible part of each label starts.
    static func starts(_ parts: [String], from start: Double, to end: Double) -> [Double] {
        let widths = parts.map { ink($0).width }
        let gap = (end - start - widths.reduce(0, +)) / Double(parts.count + 1)
        return parts.indices.map { index in
            start + gap * Double(index + 1) + widths[..<index].reduce(0, +)
        }
    }
}

// SwiftUI puts its own text back in the menu bar, so the only way to keep room for text drawn by Battery+
// is to ask for spaces that are just as wide.
enum Blank {
    static let spaces = [
        "\u{2007}", "\u{2008}", "\u{2009}", "\u{200A}", "\u{2006}", "\u{2005}", "\u{2004}", "\u{205F}",
        "\u{2002}", "\u{00A0}",
    ]

    // Text in the menu bar is centered without counting spaces at the end, which would push it to the right.
    // This has no width, but makes them count.
    static let end = "\u{200C}"

    static func text(width: Double, measure: (String) -> Double) -> String {
        let sizes = spaces.map { ($0, measure($0)) }.filter { $0.1 > 0.5 }
        guard let widest = sizes.max(by: { $0.1 < $1.1 }) else { return " " }
        // Mostly wide spaces, then whichever few fit the rest best.
        let start = String(repeating: widest.0, count: max(0, Int(width / widest.1) - 1))
        let rest = width - Double(start.count) * widest.1
        var best = ("", rest)
        func add(_ text: String, _ left: Double, from index: Int, more: Int) {
            if abs(left) < abs(best.1) {
                best = (text, left)
            }
            guard more > 0, left > 0 else { return }
            for next in index..<sizes.count {
                add(text + sizes[next].0, left - sizes[next].1, from: next, more: more - 1)
            }
        }
        add("", rest, from: 0, more: 5)
        return start + best.0
    }
}
