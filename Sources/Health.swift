import Foundation

struct BatteryHealth: Equatable {
    var maximumCapacity: String?
    var condition: String?

    var maximumPercent: Int? { maximumCapacity.flatMap { Int($0.filter(\.isNumber)) } }

    // macOS works out its own maximum capacity, which the raw battery numbers don't match.
    static func read() -> BatteryHealth? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(data)
    }

    static func parse(_ data: Data) -> BatteryHealth? {
        guard let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = report["SPPowerDataType"] as? [[String: Any]],
              let info = sections.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first else { return nil }
        let condition = info["sppower_battery_health"] as? String
        return BatteryHealth(maximumCapacity: info["sppower_battery_health_maximum_capacity"] as? String,
                             condition: condition == "Good" ? "Normal" : condition == nil ? nil : "Service Recommended")
    }
}
