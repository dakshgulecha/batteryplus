import SwiftUI

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--print") {
            printReading()
        } else {
            BatteryPlusApp.main()
        }
    }
}

struct BatteryPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let monitor = Monitor.shared

    var body: some Scene {
        MenuBarExtra {
            Panel(monitor: monitor)
        } label: {
            MenuBarLabel(item: monitor.menu_bar)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            MenuPlacement.shared.start()
            Setup.shared.showOnFirstLaunch()
        }
    }

    // Clicking the Dock icon, or opening the app again, brings the setup window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { Setup.shared.bringForward() }
        return true
    }
}

// For checking the numbers from Terminal.
private func printReading() {
    guard var reading = BatteryReading.current() else { return print("No battery found") }
    if !CommandLine.arguments.contains("--slow"), let live = Sensors()?.read() {
        reading.apply(live)
    }
    let lines = [
        "live=\(reading.is_live)",
        "updated=\(Int(reading.updated?.timeIntervalSince1970 ?? 0))",
        "state=\(reading.state)",
        "percent=\(reading.percent ?? -1)",
        "battery=\(formatWatts(reading.battery_watts))",
        "per_hour=\(String(format: "%.1f", reading.percent_per_hour ?? 0))%",
        "rating=\(formatWatts(reading.charger_rating_watts))",
        "limit=\(formatWatts(reading.negotiated_watts))",
        "drawn=\(formatWatts(reading.drawn_watts))",
        "mac=\(formatWatts(reading.mac_watts))",
        "usb=\(formatWatts(reading.usb_watts))",
        "to_80=\(formatMinutes(reading.minutes(to: 80)))",
        "to_100=\(formatMinutes(reading.minutes_to_full))",
    ]
    print(lines.joined(separator: "\n"))
    for device in Energy.usbDevices() {
        print("usb=\(device.name) up_to=\(formatWatts(device.max_watts))")
    }
    for app in Energy.topApps() {
        print("app=\(app.name) score=\(app.score) can_quit=\(Quit.target(for: app) != nil)")
    }
}
