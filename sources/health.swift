import Foundation

struct BatteryHealth: Equatable {
    var maximum_capacity: String?
    var condition: String?

    var maximum_percent: Int? { maximum_capacity.flatMap { Int($0.filter(\.isNumber)) } }

    // macOS works out its own maximum capacity, which the raw battery numbers don't match.
    static func read() -> BatteryHealth? {
        Tool.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]).flatMap { parse($0.output) }
    }

    static func parse(_ data: Data) -> BatteryHealth? {
        guard let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let sections = report["SPPowerDataType"] as? [[String: Any]],
            let info = sections.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first
        else { return nil }
        let condition = info["sppower_battery_health"] as? String
        return BatteryHealth(
            maximum_capacity: info["sppower_battery_health_maximum_capacity"] as? String,
            condition: condition == "Good" ? "Normal" : condition == nil ? nil : "Service Recommended"
        )
    }
}
