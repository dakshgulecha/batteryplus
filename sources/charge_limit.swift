import Foundation

// macOS only offers 80% and up. The helper saves lower limits, which macOS 27 then follows.
enum ChargeLimit {
    static let helper = "/Library/PrivilegedHelperTools/batteryplus-limit"
    static let lowest = 10

    static var bundled_helper: String? { Bundle.main.path(forAuxiliaryExecutable: "batteryplus-limit") }

    static var can_go_lower: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 && bundled_helper != nil
    }

    static func choices(system: [Int], can_go_lower: Bool) -> [Int] {
        can_go_lower && !system.isEmpty ? Array(lowest...100) : system
    }

    static func nearest(to position: Double, in choices: [Int]) -> Int? {
        choices.min { abs(Double($0) - position) < abs(Double($1) - position) }
    }

    static func setWithHelper(_ limit: Int) -> Bool {
        Tool.run("/usr/bin/sudo", ["-n", helper, String(limit)])?.succeeded == true
    }
}
