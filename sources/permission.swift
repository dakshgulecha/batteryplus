import Foundation

// Lets Battery+ switch Low Power Mode and set lower limits without asking for a password each time.
enum Permission {
    static var allows_low_power: Bool { FileManager.default.fileExists(atPath: rulePath(uid: getuid())) }
    static var allows_limits: Bool {
        allows_low_power && FileManager.default.isExecutableFile(atPath: ChargeLimit.helper)
    }
    static var is_complete: Bool { ChargeLimit.can_go_lower ? allows_limits : allows_low_power }

    static func rulePath(uid: uid_t) -> String {
        "/etc/sudoers.d/batteryplus-\(uid)"
    }

    static func rule(uid: uid_t, limits: Bool) -> String {
        var commands = [false, true].map { is_on in
            "/usr/bin/pmset " + LowPower.arguments(on: is_on).joined(separator: " ")
        }
        if limits {
            commands.append(ChargeLimit.helper)
        }
        return "#\(uid) ALL=(root) NOPASSWD: " + commands.joined(separator: ", ")
    }

    static func installCommand(uid: uid_t, bundled_helper: String?) -> String {
        let path = rulePath(uid: uid)
        // sudo ignores file names with a dot, so the draft never takes effect.
        let install_rule = """
            umask 077; \
            f=$(/usr/bin/mktemp \(path).XXXXXX) || exit 1; \
            /usr/bin/printf '%s\\n' '\(rule(uid: uid, limits: bundled_helper != nil))' > "$f" \
            && /usr/sbin/chown root:wheel "$f" \
            && /bin/chmod 0440 "$f" \
            && /usr/sbin/visudo -cf "$f" >/dev/null \
            && /bin/mv -f "$f" \(path) \
            || { /bin/rm -f "$f"; exit 1; }
            """
        guard let bundled_helper else { return install_rule }

        let helper = ChargeLimit.helper
        let folder = (helper as NSString).deletingLastPathComponent
        let source = bundled_helper.replacingOccurrences(of: "'", with: "'\\''")
        // Goes last, because the helper being there means the rule is too.
        let install_helper = """
            /bin/mkdir -p -m 755 \(folder); \
            h=$(/usr/bin/mktemp \(helper).XXXXXX) || exit 1; \
            /bin/cat '\(source)' > "$h" \
            && /usr/sbin/chown root:wheel "$h" \
            && /bin/chmod 0755 "$h" \
            && /bin/mv -f "$h" \(helper) \
            || { /bin/rm -f "$h"; exit 1; }
            """
        return install_rule + "; " + install_helper
    }

    static func appleScript(uid: uid_t, bundled_helper: String?) -> String {
        let command = installCommand(uid: uid, bundled_helper: bundled_helper)
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let limits = bundled_helper == nil ? "" : " and set charge limits"
        let prompt =
            "Battery+ wants to switch Low Power Mode\(limits) without asking for your password each time."
        return "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
    }

    static func request() -> Bool {
        let helper = ChargeLimit.can_go_lower ? ChargeLimit.bundled_helper : nil
        let script = appleScript(uid: getuid(), bundled_helper: helper)
        return Tool.run("/usr/bin/osascript", ["-e", script])?.succeeded == true && is_complete
    }
}
