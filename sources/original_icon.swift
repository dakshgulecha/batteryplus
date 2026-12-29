import AppKit

enum OriginalIcon {
    static var is_hidden: Bool {
        let app = "com.apple.controlcenter" as CFString
        CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let value = CFPreferencesCopyValue(
            "Battery" as CFString,
            app,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )
        return isHidden(setting: (value as? NSNumber)?.intValue)
    }

    // Control Center saves 8 or 24 for hidden and 2 or 18 for shown.
    // A new Mac has no value and shows the icon.
    static func isHidden(setting: Int?) -> Bool {
        (setting ?? 0) & 8 != 0
    }

    static func openSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
        )
    }
}
