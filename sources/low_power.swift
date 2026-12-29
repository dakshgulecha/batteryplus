enum LowPower {
    static func arguments(on: Bool) -> [String] {
        ["-a", "lowpowermode", on ? "1" : "0"]
    }

    static func set(_ on: Bool) -> Bool {
        Tool.run("/usr/bin/sudo", ["-n", "/usr/bin/pmset"] + arguments(on: on))?.succeeded == true
    }
}
