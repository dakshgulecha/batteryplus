import AppKit

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok {
        failures += 1
    }
}
func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.05) -> Bool {
    a.map { abs($0 - b) <= tolerance } ?? false
}

let base: [String: Any] = [
    "UpdateTime": 1_798_124_944, "CurrentCapacity": 11, "InstantAmperage": 2696, "Voltage": 11961,
    "ExternalConnected": true, "FullyCharged": false, "AvgTimeToFull": 134, "AvgTimeToEmpty": 65535,
    "BatteryData": ["AppleRawCurrentCapacity": 328, "AppleRawMaxCapacity": 3278],
    "PowerTelemetryData": ["SystemPowerIn": 46541, "SystemLoad": 14471],
    "PowerDistribution": ["IPDInputPower": 48000], "AdapterDetails": ["Watts": 65],
]
func reading(_ changes: [String: Any] = [:]) -> BatteryReading {
    BatteryReading(base.merging(changes) { $1 })
}

let charging_reading = reading()
check("charging state", charging_reading.state == .charging)
check("charging watts", near(charging_reading.battery_watts, 32.25))
check("percent per hour", near(charging_reading.percent_per_hour, 82.2))
check("time to 80%", charging_reading.minutes(to: 80) == 51)
check("time to 100% from macOS", charging_reading.minutes_to_full == 134)
check("65535 means unknown", charging_reading.minutes_to_empty == nil)
check(
    "power split",
    near(charging_reading.charger_rating_watts, 65) && near(charging_reading.negotiated_watts, 48)
        && near(charging_reading.drawn_watts, 46.541)
        && near(charging_reading.system_watts, 14.471)
)

let draining = reading([
    "ExternalConnected": false, "InstantAmperage": NSNumber(value: UInt64(bitPattern: -900)),
    "AvgTimeToEmpty": 200,
])
check("draining state", draining.state == .draining)
check("draining watts negative", near(draining.battery_watts, -10.76))
check("draining hides charger", draining.charger_rating_watts == nil && draining.drawn_watts == nil)
check("draining has no time to 80%", draining.minutes(to: 80) == nil && draining.minutes_to_empty == 200)

check("draining while plugged in", reading(["InstantAmperage": -500]).state == .draining)
check("full", reading(["FullyCharged": true, "InstantAmperage": 0]).state == .full)
check("paused", reading(["InstantAmperage": 0]).state == .paused)
check(
    "past 80%",
    reading(["BatteryData": ["AppleRawCurrentCapacity": 2900, "AppleRawMaxCapacity": 3278]]).minutes(to: 80)
        == nil
)

let missing = BatteryReading([:])
check(
    "missing values",
    missing.state == .unknown && missing.battery_watts == nil && missing.percent_per_hour == nil
        && missing.minutes(to: 80) == nil
)
check("missing shown as dash", formatWatts(nil) == "–" && formatMinutes(nil) == "–")
check(
    "minutes format",
    formatMinutes(134) == "2 h 14 min" && formatMinutes(51) == "51 min" && formatMinutes(120) == "2 h"
)

let with_usb = reading([
    "PowerOutDetails": [["Watts": 14414], ["Watts": 0]], "PowerTelemetryData": ["SystemLoad": 24200],
])
check("USB watts", near(with_usb.usb_watts, 14.414) && near(with_usb.mac_watts, 9.786))
check("no USB data", charging_reading.usb_watts == nil && near(charging_reading.mac_watts, 14.471))

let table = Energy.parse("PID POWER\n1 99.0\n\nPID    POWER\n620    29.0 \n1524   14.2 \nbad line\n")
check(
    "top uses last table",
    table.count == 2 && table[0].pid == 620 && table[0].score == 29 && table[1].score == 14.2
)
check("top with no table", Energy.parse("").isEmpty)
check(
    "helper belongs to app",
    Energy.appName(
        path: "/Applications/Firefox.app/Contents/MacOS/plugin-container.app/Contents/MacOS/plugin-container"
    ) == "Firefox"
)
check(
    "plain process name",
    Energy.appName(path: "/usr/libexec/duetexpertd") == "duetexpertd" && Energy.appName(path: "") == "Other"
)
check(
    "grouped and ranked",
    Energy.group([("A", 3, 1), ("B", 5, 2), ("A", 4, 3), ("C", 0.1, 4)], limit: 5) == [
        AppEnergy(name: "A", score: 7, pids: [1, 3]), AppEnergy(name: "B", score: 5, pids: [2]),
    ]
)

let ipad = USBDevice([
    "locationID": 1, "USB Product Name": "iPad", "bDeviceClass": 0, "UsbPowerSinkCapability": 2400,
    "UsbPowerSinkAllocation": 900,
])
check("USB device limit", ipad?.name == "iPad" && near(ipad?.max_watts, 12))
check("USB hub left out", USBDevice(["locationID": 1, "USB Product Name": "Hub", "bDeviceClass": 9]) == nil)
check(
    "USB device without limit",
    USBDevice(["locationID": 1, "USB Product Name": "Mouse"])?.max_watts == nil
)
check(
    "can quit normal apps",
    Quit.isQuittable(path: "/Applications/Firefox.app")
        && Quit.isQuittable(path: "/System/Applications/System Settings.app")
)
check(
    "can't quit macOS parts or helpers",
    !Quit.isQuittable(path: "/System/Library/CoreServices/Finder.app")
        && !Quit.isQuittable(path: "/Applications/Firefox.app/Contents/MacOS/plugin-container.app")
)

let held = reading(["InstantAmperage": 0, "CurrentCapacity": 80])
check("status held at limit", held.status(limit: 80) == "Charged to 80% Limit")
check(
    "status held above limit",
    held.status(limit: 60) == "Not charging, above 60% limit"
        && held.status(limit: 79) == "Charged to 79% Limit"
)
check(
    "status held below limit",
    held.status(limit: 90) == "Not Charging" && held.status(limit: nil) == "Not Charging"
)
check(
    "status charging",
    charging_reading.status(limit: nil) == "2 h 14 min until full"
        && charging_reading.status(limit: 80) == "About 51 min until 80% limit"
)
check("status on battery", draining.status(limit: 80) == "3 h 20 min remaining")
check("status full", reading(["FullyCharged": true]).status(limit: nil) == "Fully Charged")
check(
    "icon colours",
    IconState(percent: 80).tint == .automatic && IconState(percent: 15).tint == .red
        && IconState(percent: 15, plugged_in: true).tint == .automatic
        && IconState(percent: 80, low_power: true).tint == .yellow
)
func pixels(_ state: IconState, hand_drawn: Bool, _ look: NSAppearance.Name = .darkAqua) -> Data? {
    let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 62,
        pixelsHigh: 36,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
    let image = state.image(hand_drawn: hand_drawn)
    NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
        image.draw(in: NSRect(x: 0, y: 0, width: 62, height: 36))
    }
    return picture.tiffRepresentation
}
check(
    "hand-drawn icon shows every percentage",
    Set((0...100).map { pixels(IconState(percent: $0), hand_drawn: true) }).count == 101
)
check(
    "hand-drawn icon follows light and dark",
    pixels(IconState(percent: 60), hand_drawn: true)
        != pixels(IconState(percent: 60), hand_drawn: true, .aqua)
)
check(
    "hand-drawn icon shows charging",
    pixels(IconState(percent: 60), hand_drawn: true)
        != pixels(IconState(percent: 60, plugged_in: true), hand_drawn: true)
)
check(
    "only the plain icon is recolored by macOS",
    IconState(percent: 60).image(hand_drawn: false).isTemplate
        && !IconState(percent: 60).image(hand_drawn: true).isTemplate
        && !IconState(percent: 15).image(hand_drawn: false).isTemplate
)
check("icon description", IconState(percent: 80, plugged_in: true).description == "Battery 80%, plugged in")

var history = History()
let start_time = 1_798_124_944
history.add(reading())
history.add(reading())
check("same reading not repeated", history.samples.count == 1)
history.add(reading(["UpdateTime": start_time + 41]))
check("new reading added", history.samples.count == 2 && history.samples[1].segment == 0)
history.add(reading(["UpdateTime": start_time + 3600]))
check("sleep breaks the line", history.samples.last?.segment == 1)
history.add(reading(["UpdateTime": start_time + 7 * 3600]))
check("only 6 hours kept", history.samples.count == 2)
history.add(missing)
check("missing reading ignored", history.samples.count == 2)

var live_reading = reading()
live_reading.apply(
    LivePower(milliamps: 2885, millivolts: 12000, remaining_mah: 500, drawn_watts: 45.9, system_watts: 11.3)
)
check(
    "live values replace slow ones",
    live_reading.is_live && near(live_reading.battery_watts, 34.62) && near(live_reading.drawn_watts, 45.9)
        && near(live_reading.mac_watts, 11.3)
        && live_reading.current_mah == 500 && live_reading.percent == 11
)
var on_battery = reading(["ExternalConnected": false, "PowerOutDetails": [["Watts": 14400]]])
on_battery.apply(
    LivePower(milliamps: -2300, millivolts: 10800, remaining_mah: nil, drawn_watts: 0, system_watts: 9)
)
check(
    "live on battery",
    on_battery.state == .draining && near(on_battery.system_watts, 24.84) && near(on_battery.mac_watts, 10.44)
        && on_battery.drawn_watts == nil
        && on_battery.current_mah == 328
)
check("sensor signed value", Sensors.decode([0x9C, 0xFF], type: "si16") == -100)
check("sensor float", Sensors.decode([0, 0, 0x28, 0x42], type: "flt ") == 42)
check(
    "sensor unknown type",
    Sensors.decode([1], type: "hex_") == nil && Sensors.decode([1], type: "si16") == nil
)

var long_history = History()
for i in 0..<5000 {
    long_history.add(reading(["UpdateTime": start_time + i + (i >= 2500 ? 600 : 0)]))
}
let plot = long_history.plotted()
check(
    "long graph thinned",
    plot.count <= 303 && plot.count > 200 && plot.allSatisfy { near($0.watts, 32.25) }
)
check(
    "thinned graph keeps gap and order",
    Set(plot.map(\.segment)) == [0, 1] && zip(plot, plot.dropFirst()).allSatisfy { $0.date < $1.date }
)
check("short graph untouched", history.plotted() == history.samples)

let low_power_rule =
    "#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 0, /usr/bin/pmset -a lowpowermode 1"
check(
    "rule allows only the two Low Power commands",
    Permission.rule(uid: 501, limits: false) == low_power_rule
)
check(
    "rule adds only the limit helper",
    Permission.rule(uid: 501, limits: true) == low_power_rule
        + ", /Library/PrivilegedHelperTools/batteryplus-limit"
)
check(
    "rule file name isn't ignored by sudo",
    !(Permission.rulePath(uid: 501) as NSString).lastPathComponent.contains(".")
)
check(
    "helper path is quoted",
    Permission.installCommand(uid: 501, bundled_helper: "/A b/it's").contains("/bin/cat '/A b/it'\\''s' >")
)
check(
    "no helper without limits",
    !Permission.installCommand(uid: 501, bundled_helper: nil).contains("PrivilegedHelperTools")
)

let macos_limits = [80, 85, 90, 95, 100]
check(
    "limits from 10 to 100",
    ChargeLimit.choices(system: macos_limits, can_go_lower: true) == Array(10...100)
)
check(
    "older macOS keeps its limits",
    ChargeLimit.choices(system: macos_limits, can_go_lower: false) == macos_limits
)
check("no limits without macOS support", ChargeLimit.choices(system: [], can_go_lower: true).isEmpty)
check(
    "slider stops at 10",
    ChargeLimit.nearest(to: 0, in: Array(10...100)) == 10
        && ChargeLimit.nearest(to: 62.6, in: Array(10...100)) == 63
)
check("slider snaps to macOS limits", ChargeLimit.nearest(to: 83, in: macos_limits) == 85)
let above = reading(["InstantAmperage": -500, "CurrentCapacity": 70])
let drain_minutes = above.minutesUntilDrained(limit: 60)
check(
    "time to drain to limit",
    drain_minutes == above.max_mah.map { Int((10.0 / (500.0 / Double($0) * 100) * 60).rounded()) }
        && drain_minutes != nil
)
check(
    "no drain time on battery or below limit",
    above.minutesUntilDrained(limit: 80) == nil && draining.minutesUntilDrained(limit: 5) == nil
)
check(
    "status draining to limit",
    above.status(limit: 60) == "Draining to 60% in \(formatMinutes(drain_minutes))"
)

let report =
    #"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_cycle_count":464,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"84%"}}]}"#
check(
    "battery health",
    BatteryHealth.parse(Data(report.utf8)) == BatteryHealth(maximum_capacity: "84%", condition: "Normal")
)
check(
    "poor battery health",
    BatteryHealth.parse(Data(report.replacingOccurrences(of: "Good", with: "Poor").utf8))?.condition
        == "Service Recommended"
)
let worn = reading(["CurrentCapacity": 76, "BatteryData": ["DesignCapacity": 4382]])
check("health percent", BatteryHealth.parse(Data(report.utf8))?.maximum_percent == 84)
check(
    "capacity from macOS percentages",
    worn.capacityNow(health: 83) == 3637 && worn.chargeNow(health: 83) == 2764
)
check(
    "no capacity without health or design",
    worn.capacityNow(health: nil) == nil
        && reading(["BatteryData": [String: Any]()]).capacityNow(health: 83) == nil
)
check("no battery health", BatteryHealth.parse(Data("{}".utf8)) == nil)

var warm = charging_reading
warm.celsius = 34.1
check(
    "menu bar text",
    MenuBarExtraItem.labels(for: [.time, .watts], warm, limit: 80).text
        == "\(formatWatts(warm.drawn_watts, digits: 0))  0:51"
)
check(
    "menu bar text in a fixed order",
    MenuBarExtraItem.labels(for: Set(MenuBarExtraItem.allCases), warm, limit: 80).text.hasSuffix(
        "0:51  \(formatTemperature(34.1, unit: false))"
    )
)
check(
    "menu bar icon only",
    MenuBarExtraItem.labels(for: [], warm, limit: 80).text.isEmpty
        && MenuBarExtraItem.labels(for: [.watts], nil, limit: nil).text.isEmpty
)
check("menu bar time on battery", MenuBarExtraItem.time.text(draining, limit: 80) == "3:20")
check("status using battery below limit", above.status(limit: 80) == "Plugged in, but using the battery")

let noon = Date(timeIntervalSince1970: 1_798_124_944)
check(
    "finish time",
    charging_reading.finishTime(limit: 80, from: noon) == noon.addingTimeInterval(51 * 60)
        && charging_reading.finishTime(limit: nil, from: noon) == noon.addingTimeInterval(134 * 60)
)
check(
    "no finish time unless charging",
    draining.finishTime(limit: 80) == nil && held.finishTime(limit: 80) == nil
)
check("time it runs out", draining.emptyTime(from: noon) == noon.addingTimeInterval(200 * 60))
check(
    "no run-out time while plugged in",
    charging_reading.emptyTime() == nil
        && reading(["InstantAmperage": -500, "AvgTimeToEmpty": 200]).emptyTime() == nil
)
check(
    "never zero minutes",
    reading(["BatteryData": ["AppleRawCurrentCapacity": 2622, "AppleRawMaxCapacity": 3278]]).minutes(to: 80)
        == 1
)

check("original icon hidden", OriginalIcon.isHidden(setting: 8) && OriginalIcon.isHidden(setting: 24))
check(
    "original icon shown",
    !OriginalIcon.isHidden(setting: 2) && !OriginalIcon.isHidden(setting: 18)
        && !OriginalIcon.isHidden(setting: nil)
)

let screen = NSRect(x: 0, y: 0, width: 1680, height: 1050)
func menuX(_ x: CGFloat, icon: CGFloat, mouse: CGFloat, y: CGFloat = 1040) -> CGFloat {
    MenuPosition.x(
        for: NSRect(x: x, y: 500, width: 320, height: 445),
        icon_width: icon,
        mouse: NSPoint(x: mouse, y: y),
        screen: screen
    )
}
func iconLeft(_ menuX: CGFloat, icon: CGFloat, mouse: CGFloat) -> CGFloat? {
    MenuPosition.iconLeft(
        menu: NSRect(x: menuX, y: 500, width: 320, height: 445),
        icon_width: icon,
        mouse: NSPoint(x: mouse, y: 1040)
    )
}
check(
    "icon found from the menu",
    iconLeft(1317, icon: 80, mouse: 1370) == 1317 && iconLeft(1277, icon: 80, mouse: 1590) == 1517
)
check("icon not guessed when the pointer is elsewhere", iconLeft(1317, icon: 80, mouse: 1500) == nil)
check(
    "menu opens in one place whatever the icon",
    menuX(1352, icon: 47, mouse: 1370) == 1352 && menuX(1077, icon: 42, mouse: 1375) == 1352
)
check("menu left alone away from the edge", menuX(700, icon: 42, mouse: 715) == 700)
check("menu left alone when clicking inside it", menuX(700, icon: 42, mouse: 1000, y: 600) == 700)
check("menu left alone without an icon width", menuX(700, icon: 0, mouse: 1000) == 700)
check("menu stays on screen", menuX(1340, icon: 20, mouse: 1650) == 1352)

func using(_ milliamps: Int, percent: Int = 80, plugged_in: Bool = false) -> BatteryReading {
    reading([
        "InstantAmperage": -milliamps, "CurrentCapacity": percent, "AppleRawMaxCapacity": 4000,
        "AvgTimeToEmpty": 200, "ExternalConnected": plugged_in,
    ])
}
var live = LiveEstimate()
func run(_ milliamps: Int, from start: Int, to end: Int, every step: Int = 1, percent: Int = 80)
    -> BatteryReading
{
    var last = using(milliamps, percent: percent)
    for second in stride(from: start, through: end, by: step) {
        last = using(milliamps, percent: percent)
        live.update(&last, now: noon.addingTimeInterval(Double(second)))
    }
    return last
}
check("macOS's time at first", run(1000, from: 0, to: 10).minutes_to_empty == 200)
check("live time after 20 seconds", run(1000, from: 11, to: 60).minutes_to_empty == 190)
live.restart()
let switching = run(400, from: 61, to: 75)
check(
    "estimating after Low Power changes",
    switching.minutes_to_empty == nil && switching.status(limit: 80) == "Estimating time remaining…"
        && MenuBarExtraItem.time.text(switching, limit: 80) == "–:––"
)
check("new time soon after", run(400, from: 76, to: 90).minutes_to_empty == 480)
check("works with the menu closed", run(400, from: 93, to: 150, every: 3).minutes_to_empty == 480)
check(
    "a short burst doesn't take over",
    (300...480).contains(run(1500, from: 151, to: 165).minutes_to_empty ?? 0)
)
check("exact minutes in the last hour", run(3000, from: 166, to: 400, percent: 20).minutes_to_empty == 16)
check("estimating after sleep", run(400, from: 4000, to: 4005).minutes_to_empty == nil)
var charging = using(-2000, plugged_in: true)
live.update(&charging, now: noon.addingTimeInterval(4006))
check("nothing to estimate while charging", charging.minutes_to_empty == 200)

var steady = LiveEstimate()
var ends = Set<Date?>()
for second in 0...1200 {
    var r = using(1000, percent: 80 - second / 144)
    r.minutes_to_empty = 200
    steady.update(&r, now: noon.addingTimeInterval(Double(second)))
    if second > 30 {
        ends.insert(r.emptyTime(from: noon.addingTimeInterval(Double(second))))
    }
}
check(
    "run-out time holds still",
    ends.count <= 2 && ends.allSatisfy { abs(($0 ?? noon).timeIntervalSince(noon) / 60 - 192) <= 6 }
)
check(
    "run-out time in the menu bar",
    MenuBarExtraItem.emptyTime.text(draining, limit: 80)?.hasPrefix("until ") == true
)
check("run-out time while estimating", MenuBarExtraItem.emptyTime.text(switching, limit: 80) == "until –:––")
check(
    "no run-out time in the menu bar while plugged in",
    MenuBarExtraItem.emptyTime.text(charging_reading, limit: 80) == nil
)

func hover(_ chosen: Set<MenuBarExtraItem>, _ r: BatteryReading) -> (time: String, other: String)? {
    let labels = MenuBarExtraItem.labels(for: chosen, r, limit: 80)
    return labels.swap.map { (labels.parts[$0.index], $0.other) }
}
let left_first = hover([.watts, .time, .temperature], draining)
let end_first = hover([.emptyTime], draining)
check(
    "hovering over time left shows when it runs out",
    left_first?.time == "3:20" && left_first?.other.contains(":") == true && left_first?.other != "3:20"
)
check(
    "hovering over when it runs out shows time left",
    end_first?.time.hasPrefix("until ") == true && end_first?.other == "3:20 left"
)
check("nothing changes with both", hover([.time, .emptyTime], draining) == nil)
check("nothing to hover without a time", hover([.watts], draining) == nil && hover([.time], switching) == nil)
check(
    "hovering while charging shows when it's done",
    hover([.time], charging_reading)?.other.contains(":") == true
)
check("short clock has no letters", !formatShortClock(noon).contains(where: \.isLetter))

let menu_font: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
]
func textWidth(_ text: String) -> Double {
    NSAttributedString(string: text, attributes: menu_font).size().width
}
check(
    "blank is as wide as the time",
    ["0:05", "3:25", "10:40", "until 04:26", "until 12:30 PM"].allSatisfy {
        let blank = Blank.text(width: textWidth($0), measure: textWidth)
        return abs(textWidth(blank) - textWidth($0)) < 0.2 && blank.allSatisfy(\.isWhitespace)
    }
)

let combinations = (1..<16).map { bits in
    Set(MenuBarExtraItem.allCases.enumerated().filter { bits >> $0.offset & 1 == 1 }.map(\.element))
}
check(
    "every time takes the same space, in all combinations",
    combinations.allSatisfy { chosen in
        Set(
            (1...599).map { minutes -> Double in
                var r = draining
                r.minutes_to_empty = minutes
                return MenuBarSpacing.width(MenuBarExtraItem.labels(for: chosen, r, limit: 80).parts)
            }
        ).count == 1
    }
)
check(
    "the same space everywhere, in all combinations",
    combinations.allSatisfy { chosen in
        [18, 24, 71, 111, 244, 599].allSatisfy { minutes in
            var r = draining
            r.minutes_to_empty = minutes
            r.celsius = 34.1
            let parts = MenuBarExtraItem.labels(for: chosen, r, limit: 80).parts
            let end = MenuBarSpacing.width(parts) + MenuBarSpacing.before + MenuBarSpacing.after
            let starts = MenuBarSpacing.starts(parts, from: 0, to: end)
            let widths = parts.map { MenuBarSpacing.ink($0).width }
            let ends = [0] + zip(starts, widths).map { $0 + $1 }
            let gaps = zip(starts + [end], ends).map { $0 - $1 }
            let is_even = gaps.max()! - gaps.min()! < 0.01
            return parts.count == chosen.count && is_even && gaps[0] > 14.5 && gaps[0] < 20
        }
    }
)
check("estimating takes the same space", MenuBarSpacing.width(["–:––"]) == MenuBarSpacing.width(["0:18"]))

func charging(_ percent: Int) -> BatteryReading {
    reading([
        "InstantAmperage": 900, "CurrentCapacity": percent, "AvgTimeToFull": 70, "ExternalConnected": true,
    ])
}
let everything = Set(MenuBarExtraItem.allCases)
check(
    "limit reached while still charging a little",
    [80, 81].allSatisfy {
        charging($0).status(limit: 80) == "Charged to 80% Limit" && charging($0).finishTime(limit: 80) == nil
            && MenuBarExtraItem.time.text(charging($0), limit: 80) == nil
    }
)
let stopped = reading([
    "InstantAmperage": 0, "CurrentCapacity": 80, "AvgTimeToFull": 70, "ExternalConnected": true,
])
check(
    "no time in the menu bar at the limit",
    stopped.status(limit: 80) == "Charged to 80% Limit"
        && !MenuBarExtraItem.labels(for: everything, stopped, limit: 80).text.contains(":")
)
check("time shown before the limit", MenuBarExtraItem.time.text(charging(75), limit: 80) != nil)
check(
    "time until full when macOS charges past the limit",
    charging(90).status(limit: 80) == "\(formatMinutes(70)) until full"
)
check("time until full without a limit", charging(80).status(limit: nil) == "\(formatMinutes(70)) until full")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
