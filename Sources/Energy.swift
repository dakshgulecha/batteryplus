import Foundation
import IOKit

struct AppEnergy: Identifiable, Equatable {
    let name: String
    let score: Double
    var pids: [Int32] = []
    var id: String { name }
}

struct USBDevice: Identifiable, Equatable {
    let id: Int
    let name: String
    let maxWatts: Double?

    init?(_ p: [String: Any]) {
        func int(_ key: String) -> Int? { (p[key] as? NSNumber)?.intValue }
        guard let location = int("locationID"), let product = p["USB Product Name"] as? String,
              ![9, 17].contains(int("bDeviceClass") ?? 0) else { return nil }
        id = location
        name = int("idVendor") == 0x0b95 ? "Network adapter (\(product))" : product
        let milliamps = max(int("UsbPowerSinkCapability") ?? 0, int("UsbPowerSinkAllocation") ?? 0)
        maxWatts = milliamps > 0 ? Double(milliamps) * 5 / 1000 : nil
    }
}

enum Energy {
    static func topApps(limit: Int = 5) -> [AppEnergy] {
        let top = Process()
        top.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        // The first sample covers no time, so two are needed.
        top.arguments = ["-l", "2", "-s", "2", "-stats", "pid,power"]
        let pipe = Pipe()
        top.standardOutput = pipe
        top.standardError = FileHandle.nullDevice
        guard (try? top.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        top.waitUntilExit()
        let scores = parse(String(decoding: data, as: UTF8.self)).filter { $0.pid != top.processIdentifier }
        return group(scores.map { (appName(path: path(of: $0.pid)), $0.score, $0.pid) }, limit: limit)
    }

    static func parse(_ output: String) -> [(pid: Int32, score: Double)] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.hasPrefix("PID") }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let f = line.split(separator: " ")
            guard f.count >= 2, let pid = Int32(f[0]), let score = Double(f[1]) else { return nil }
            return (pid, score)
        }
    }

    static func group(_ items: [(name: String, score: Double, pid: Int32)], limit: Int) -> [AppEnergy] {
        Dictionary(grouping: items, by: \.name)
            .map { AppEnergy(name: $0.key, score: $0.value.map(\.score).reduce(0, +), pids: $0.value.map(\.pid)) }
            .filter { $0.score >= 0.5 }
            .sorted { ($0.score, $1.name) > ($1.score, $0.name) }
            .prefix(limit).map { $0 }
    }

    static func appName(path: String) -> String {
        if path.isEmpty { return "Other" }
        let parts = path.split(separator: "/").map(String.init)
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        let name = parts.last ?? "Other"
        return name == "WindowServer" ? "Drawing the screen" : name
    }

    private static func path(of pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    static func usbDevices() -> [USBDevice] {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOUSBHostDevice")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices: [USBDevice] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var props: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = props?.takeRetainedValue() as? [String: Any], let device = USBDevice(dict) else { continue }
            devices.append(device)
        }
        return devices.sorted { ($0.maxWatts ?? 0, $1.name) > ($1.maxWatts ?? 0, $0.name) }
    }
}
