import Foundation

enum MenuBarExtraItem: String, CaseIterable, Identifiable {
    case watts, time, temperature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watts: return "Watts"
        case .time: return "Time Left"
        case .temperature: return "Temperature"
        }
    }

    func text(_ r: BatteryReading, limit: Int?) -> String? {
        switch self {
        case .watts:
            let watts = r.state == .draining ? r.batteryWatts.map(abs) : r.pluggedIn ? r.drawnWatts : r.batteryWatts.map(abs)
            return watts.map { formatWatts($0, digits: 0) }
        case .time:
            let minutes = r.minutesUntilDrained(limit: limit) ?? r.minutesUntilCharged(limit: limit)
                ?? (r.state == .draining && !r.pluggedIn ? r.minutesToEmpty : nil)
            if minutes == nil, r.state == .draining, !r.pluggedIn { return "–:––" }
            return minutes.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
        case .temperature:
            return r.celsius.map { formatTemperature($0, unit: false) }
        }
    }

    static func text(for chosen: Set<MenuBarExtraItem>, _ r: BatteryReading?, limit: Int?) -> String {
        guard let r else { return "" }
        return allCases.filter(chosen.contains).compactMap { $0.text(r, limit: limit) }.joined(separator: "  ")
    }

    static var saved: Set<MenuBarExtraItem> {
        get { Set((UserDefaults.standard.stringArray(forKey: "menuBarItems") ?? []).compactMap(MenuBarExtraItem.init)) }
        set { UserDefaults.standard.set(newValue.map(\.rawValue).sorted(), forKey: "menuBarItems") }
    }
}
