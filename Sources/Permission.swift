import Foundation

enum Permission {
    static func rulePath(uid: uid_t) -> String { "/etc/sudoers.d/batteryplus-\(uid)" }

    static func rule(uid: uid_t, limits: Bool) -> String {
        var commands = [false, true].map { "/usr/bin/pmset " + LowPower.arguments(on: $0).joined(separator: " ") }
        if limits { commands.append(ChargeLimit.helper) }
        return "#\(uid) ALL=(root) NOPASSWD: " + commands.joined(separator: ", ")
    }

    static func installCommand(uid: uid_t, bundledHelper: String?) -> String {
        let path = rulePath(uid: uid)
        // sudo ignores file names with a dot, so the draft never takes effect.
        let installRule = "umask 077; f=$(/usr/bin/mktemp \(path).XXXXXX) || exit 1; "
            + "/usr/bin/printf '%s\\n' '\(rule(uid: uid, limits: bundledHelper != nil))' > \"$f\" "
            + "&& /usr/sbin/chown root:wheel \"$f\" && /bin/chmod 0440 \"$f\" "
            + "&& /usr/sbin/visudo -cf \"$f\" >/dev/null && /bin/mv -f \"$f\" \(path) || { /bin/rm -f \"$f\"; exit 1; }"
        guard let bundledHelper else { return installRule }
        // Goes last, because the helper being there means the rule is too.
        let folder = (ChargeLimit.helper as NSString).deletingLastPathComponent
        let source = "'" + bundledHelper.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return installRule + "; /bin/mkdir -p -m 755 \(folder); h=$(/usr/bin/mktemp \(ChargeLimit.helper).XXXXXX) || exit 1; "
            + "/bin/cat \(source) > \"$h\" && /usr/sbin/chown root:wheel \"$h\" && /bin/chmod 0755 \"$h\" "
            + "&& /bin/mv -f \"$h\" \(ChargeLimit.helper) || { /bin/rm -f \"$h\"; exit 1; }"
    }

    static func appleScript(uid: uid_t, bundledHelper: String?) -> String {
        let command = installCommand(uid: uid, bundledHelper: bundledHelper)
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let controls = bundledHelper == nil ? "switch Low Power Mode" : "switch Low Power Mode and set charge limits"
        let prompt = "Battery+ wants to \(controls) without asking for your password each time."
        return "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
    }

    static var allowsLowPower: Bool { FileManager.default.fileExists(atPath: rulePath(uid: getuid())) }
    static var allowsLimits: Bool { allowsLowPower && FileManager.default.isExecutableFile(atPath: ChargeLimit.helper) }
    static var isComplete: Bool { ChargeLimit.canGoLower ? allowsLimits : allowsLowPower }

    static func request() -> Bool {
        let helper = ChargeLimit.canGoLower ? ChargeLimit.bundledHelper : nil
        return run("/usr/bin/osascript", ["-e", appleScript(uid: getuid(), bundledHelper: helper)]) && isComplete
    }

    static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
