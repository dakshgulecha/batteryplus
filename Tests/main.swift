import AppKit

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}
func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.05) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

let base: [String: Any] = [
    "UpdateTime": 1_798_124_944, "CurrentCapacity": 11, "InstantAmperage": 2696, "Voltage": 11961,
    "ExternalConnected": true, "FullyCharged": false, "AvgTimeToFull": 134, "AvgTimeToEmpty": 65535,
    "BatteryData": ["AppleRawCurrentCapacity": 328, "AppleRawMaxCapacity": 3278],
    "PowerTelemetryData": ["SystemPowerIn": 46541, "SystemLoad": 14471],
    "PowerDistribution": ["IPDInputPower": 48000], "AdapterDetails": ["Watts": 65],
]
func reading(_ changes: [String: Any] = [:]) -> BatteryReading { BatteryReading(base.merging(changes) { $1 }) }

let c = reading()
check("charging state", c.state == .charging)
check("charging watts", near(c.batteryWatts, 32.25))
check("percent per hour", near(c.percentPerHour, 82.2))
check("time to 80%", c.minutesTo80 == 51)
check("time to 100% from macOS", c.minutesToFull == 134)
check("65535 means unknown", c.minutesToEmpty == nil)
check("power split", near(c.chargerRatingWatts, 65) && near(c.negotiatedWatts, 48) && near(c.drawnWatts, 46.541) && near(c.systemWatts, 14.471))

let d = reading(["ExternalConnected": false, "InstantAmperage": NSNumber(value: UInt64(bitPattern: -900)), "AvgTimeToEmpty": 200])
check("draining state", d.state == .draining)
check("draining watts negative", near(d.batteryWatts, -10.76))
check("draining hides charger", d.chargerRatingWatts == nil && d.drawnWatts == nil)
check("draining has no time to 80%", d.minutesTo80 == nil && d.minutesToEmpty == 200)

check("draining while plugged in", reading(["InstantAmperage": -500]).state == .draining)
check("full", reading(["FullyCharged": true, "InstantAmperage": 0]).state == .full)
check("paused", reading(["InstantAmperage": 0]).state == .paused)
check("past 80%", reading(["BatteryData": ["AppleRawCurrentCapacity": 2900, "AppleRawMaxCapacity": 3278]]).minutesTo80 == nil)

let e = BatteryReading([:])
check("missing values", e.state == .unknown && e.batteryWatts == nil && e.percentPerHour == nil && e.minutesTo80 == nil)
check("missing shown as dash", formatWatts(nil) == "–" && formatMinutes(nil) == "–")
check("minutes format", formatMinutes(134) == "2 h 14 min" && formatMinutes(51) == "51 min" && formatMinutes(120) == "2 h")

let u = reading(["PowerOutDetails": [["Watts": 14414], ["Watts": 0]], "PowerTelemetryData": ["SystemLoad": 24200]])
check("USB watts", near(u.usbWatts, 14.414) && near(u.macWatts, 9.786))
check("no USB data", c.usbWatts == nil && near(c.macWatts, 14.471))

let table = Energy.parse("PID POWER\n1 99.0\n\nPID    POWER\n620    29.0 \n1524   14.2 \nbad line\n")
check("top uses last table", table.count == 2 && table[0].pid == 620 && table[0].score == 29 && table[1].score == 14.2)
check("top with no table", Energy.parse("").isEmpty)
check("helper belongs to app", Energy.appName(path: "/Applications/Firefox.app/Contents/MacOS/plugin-container.app/Contents/MacOS/plugin-container") == "Firefox")
check("plain process name", Energy.appName(path: "/usr/libexec/duetexpertd") == "duetexpertd" && Energy.appName(path: "") == "Other")
check("grouped and ranked", Energy.group([("A", 3, 1), ("B", 5, 2), ("A", 4, 3), ("C", 0.1, 4)], limit: 5) == [AppEnergy(name: "A", score: 7, pids: [1, 3]), AppEnergy(name: "B", score: 5, pids: [2])])

let ipad = USBDevice(["locationID": 1, "USB Product Name": "iPad", "bDeviceClass": 0, "UsbPowerSinkCapability": 2400, "UsbPowerSinkAllocation": 900])
check("USB device limit", ipad?.name == "iPad" && near(ipad?.maxWatts, 12))
check("USB hub left out", USBDevice(["locationID": 1, "USB Product Name": "Hub", "bDeviceClass": 9]) == nil)
check("USB device without limit", USBDevice(["locationID": 1, "USB Product Name": "Mouse"])?.maxWatts == nil)
check("can quit normal apps", Quit.isQuittable(path: "/Applications/Firefox.app") && Quit.isQuittable(path: "/System/Applications/System Settings.app"))
check("can't quit macOS parts or helpers", !Quit.isQuittable(path: "/System/Library/CoreServices/Finder.app") && !Quit.isQuittable(path: "/Applications/Firefox.app/Contents/MacOS/plugin-container.app"))

let held = reading(["InstantAmperage": 0, "CurrentCapacity": 80])
check("status held at limit", held.status(limit: 80) == "Charged to 80% Limit")
check("status held above limit", held.status(limit: 60) == "Not charging, above 60% limit" && held.status(limit: 79) == "Charged to 79% Limit")
check("status held below limit", held.status(limit: 90) == "Not Charging" && held.status(limit: nil) == "Not Charging")
check("status charging", c.status(limit: nil) == "2 h 14 min until full" && c.status(limit: 80) == "About 51 min until 80% limit")
check("status on battery", d.status(limit: 80) == "3 h 20 min remaining")
check("status full", reading(["FullyCharged": true]).status(limit: nil) == "Fully Charged")
check("icon colours", IconState(percent: 80).tint == .automatic && IconState(percent: 15).tint == .red
      && IconState(percent: 15, pluggedIn: true).tint == .automatic && IconState(percent: 80, lowPower: true).tint == .yellow)
func pixels(_ state: IconState, handDrawn: Bool, _ look: NSAppearance.Name = .darkAqua) -> Data? {
    let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 62, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
    let image = state.image(handDrawn: handDrawn)
    NSAppearance(named: look)!.performAsCurrentDrawingAppearance { image.draw(in: NSRect(x: 0, y: 0, width: 62, height: 36)) }
    return picture.tiffRepresentation
}
check("hand-drawn icon shows every percentage", Set((0...100).map { pixels(IconState(percent: $0), handDrawn: true) }).count == 101)
check("hand-drawn icon follows light and dark", pixels(IconState(percent: 60), handDrawn: true) != pixels(IconState(percent: 60), handDrawn: true, .aqua))
check("hand-drawn icon shows charging", pixels(IconState(percent: 60), handDrawn: true) != pixels(IconState(percent: 60, pluggedIn: true), handDrawn: true))
check("only the plain icon is recolored by macOS", IconState(percent: 60).image(handDrawn: false).isTemplate
      && !IconState(percent: 60).image(handDrawn: true).isTemplate && !IconState(percent: 15).image(handDrawn: false).isTemplate)
check("icon description", IconState(percent: 80, pluggedIn: true).description == "Battery 80%, plugged in")

var h = History()
let t = 1_798_124_944
h.add(reading()); h.add(reading())
check("same reading not repeated", h.samples.count == 1)
h.add(reading(["UpdateTime": t + 41]))
check("new reading added", h.samples.count == 2 && h.samples[1].segment == 0)
h.add(reading(["UpdateTime": t + 3600]))
check("sleep breaks the line", h.samples.last?.segment == 1)
h.add(reading(["UpdateTime": t + 7 * 3600]))
check("only 6 hours kept", h.samples.count == 2)
h.add(e)
check("missing reading ignored", h.samples.count == 2)

var l = reading()
l.apply(LivePower(milliamps: 2885, millivolts: 12000, remainingMAh: 500, drawnWatts: 45.9, systemWatts: 11.3))
check("live values replace slow ones", l.isLive && near(l.batteryWatts, 34.62) && near(l.drawnWatts, 45.9) && near(l.macWatts, 11.3) && l.currentMAh == 500 && l.percent == 11)
var o = reading(["ExternalConnected": false, "PowerOutDetails": [["Watts": 14400]]])
o.apply(LivePower(milliamps: -2300, millivolts: 10800, remainingMAh: nil, drawnWatts: 0, systemWatts: 9))
check("live on battery", o.state == .draining && near(o.systemWatts, 24.84) && near(o.macWatts, 10.44) && o.drawnWatts == nil && o.currentMAh == 328)
check("sensor signed value", Sensors.decode([0x9C, 0xFF], type: "si16") == -100)
check("sensor float", Sensors.decode([0, 0, 0x28, 0x42], type: "flt ") == 42)
check("sensor unknown type", Sensors.decode([1], type: "hex_") == nil && Sensors.decode([1], type: "si16") == nil)

var long = History()
for i in 0..<5000 { long.add(reading(["UpdateTime": t + i + (i >= 2500 ? 600 : 0)])) }
let plot = long.plotted()
check("long graph thinned", plot.count <= 303 && plot.count > 200 && plot.allSatisfy { near($0.watts, 32.25) })
check("thinned graph keeps gap and order", Set(plot.map(\.segment)) == [0, 1] && zip(plot, plot.dropFirst()).allSatisfy { $0.date < $1.date })
check("short graph untouched", h.plotted() == h.samples)

let lowPowerRule = "#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 0, /usr/bin/pmset -a lowpowermode 1"
check("rule allows only the two Low Power commands", Permission.rule(uid: 501, limits: false) == lowPowerRule)
check("rule adds only the limit helper", Permission.rule(uid: 501, limits: true) == lowPowerRule + ", /Library/PrivilegedHelperTools/batteryplus-limit")
check("rule file name isn't ignored by sudo", !(Permission.rulePath(uid: 501) as NSString).lastPathComponent.contains("."))
check("helper path is quoted", Permission.installCommand(uid: 501, bundledHelper: "/A b/it's").contains("/bin/cat '/A b/it'\\''s' >"))
check("no helper without limits", !Permission.installCommand(uid: 501, bundledHelper: nil).contains("PrivilegedHelperTools"))

let macOSLimits = [80, 85, 90, 95, 100]
check("limits from 10 to 100", ChargeLimit.choices(system: macOSLimits, canGoLower: true) == Array(10...100))
check("older macOS keeps its limits", ChargeLimit.choices(system: macOSLimits, canGoLower: false) == macOSLimits)
check("no limits without macOS support", ChargeLimit.choices(system: [], canGoLower: true).isEmpty)
check("slider stops at 10", ChargeLimit.nearest(to: 0, in: Array(10...100)) == 10 && ChargeLimit.nearest(to: 62.6, in: Array(10...100)) == 63)
check("slider snaps to macOS limits", ChargeLimit.nearest(to: 83, in: macOSLimits) == 85)
let above = reading(["InstantAmperage": -500, "CurrentCapacity": 70])
let drainMinutes = above.minutesUntilDrained(limit: 60)
check("time to drain to limit", drainMinutes == above.maxMAh.map { Int((10.0 / (500.0 / Double($0) * 100) * 60).rounded()) } && drainMinutes != nil)
check("no drain time on battery or below limit", above.minutesUntilDrained(limit: 80) == nil && d.minutesUntilDrained(limit: 5) == nil)
check("status draining to limit", above.status(limit: 60) == "Draining to 60% in \(formatMinutes(drainMinutes))")

let report = #"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_cycle_count":464,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"84%"}}]}"#
check("battery health", BatteryHealth.parse(Data(report.utf8)) == BatteryHealth(maximumCapacity: "84%", condition: "Normal"))
check("poor battery health", BatteryHealth.parse(Data(report.replacingOccurrences(of: "Good", with: "Poor").utf8))?.condition == "Service Recommended")
let worn = reading(["CurrentCapacity": 76, "BatteryData": ["DesignCapacity": 4382]])
check("health percent", BatteryHealth.parse(Data(report.utf8))?.maximumPercent == 84)
check("capacity from macOS percentages", worn.capacityNow(health: 83) == 3637 && worn.chargeNow(health: 83) == 2764)
check("no capacity without health or design", worn.capacityNow(health: nil) == nil && reading(["BatteryData": [String: Any]()]).capacityNow(health: 83) == nil)
check("no battery health", BatteryHealth.parse(Data("{}".utf8)) == nil)

var warm = c
warm.celsius = 34.1
check("menu bar text", MenuBarExtraItem.text(for: [.time, .watts], warm, limit: 80) == "\(formatWatts(warm.drawnWatts, digits: 0))  0:51")
check("menu bar text in a fixed order", MenuBarExtraItem.text(for: Set(MenuBarExtraItem.allCases), warm, limit: 80).hasSuffix("0:51  \(formatTemperature(34.1, unit: false))"))
check("menu bar icon only", MenuBarExtraItem.text(for: [], warm, limit: 80).isEmpty && MenuBarExtraItem.text(for: [.watts], nil, limit: nil).isEmpty)
check("menu bar time on battery", MenuBarExtraItem.time.text(d, limit: 80) == "3:20")
check("status using battery below limit", above.status(limit: 80) == "Plugged in, but using the battery")

let noon = Date(timeIntervalSince1970: 1_798_124_944)
check("finish time", c.finishTime(limit: 80, from: noon) == noon.addingTimeInterval(51 * 60)
      && c.finishTime(limit: nil, from: noon) == noon.addingTimeInterval(134 * 60))
check("no finish time unless charging", d.finishTime(limit: 80) == nil && held.finishTime(limit: 80) == nil)
check("time it runs out", d.emptyTime(from: noon) == noon.addingTimeInterval(200 * 60))
check("no run-out time while plugged in", c.emptyTime() == nil
      && reading(["InstantAmperage": -500, "AvgTimeToEmpty": 200]).emptyTime() == nil)
check("never zero minutes", reading(["BatteryData": ["AppleRawCurrentCapacity": 2622, "AppleRawMaxCapacity": 3278]]).minutes(to: 80) == 1)

check("original icon hidden", OriginalIcon.isHidden(setting: 8) && OriginalIcon.isHidden(setting: 24))
check("original icon shown", !OriginalIcon.isHidden(setting: 2) && !OriginalIcon.isHidden(setting: 18) && !OriginalIcon.isHidden(setting: nil))

let screen = NSRect(x: 0, y: 0, width: 1680, height: 1050)
func menuX(_ x: CGFloat, icon: CGFloat, mouse: CGFloat, y: CGFloat = 1040) -> CGFloat {
    MenuPosition.x(for: NSRect(x: x, y: 500, width: 320, height: 445), iconWidth: icon, mouse: NSPoint(x: mouse, y: y), screen: screen)
}
check("menu opens in one place whatever the icon", menuX(1352, icon: 47, mouse: 1370) == 1352 && menuX(1077, icon: 42, mouse: 1375) == 1352)
check("menu left alone away from the edge", menuX(700, icon: 42, mouse: 715) == 700)
check("menu left alone when clicking inside it", menuX(700, icon: 42, mouse: 1000, y: 600) == 700)
check("menu left alone without an icon width", menuX(700, icon: 0, mouse: 1000) == 700)
check("menu stays on screen", menuX(1340, icon: 20, mouse: 1650) == 1352)

func using(_ mA: Int, percent: Int = 80, pluggedIn: Bool = false) -> BatteryReading {
    reading(["InstantAmperage": -mA, "CurrentCapacity": percent, "AppleRawMaxCapacity": 4000, "AvgTimeToEmpty": 200, "ExternalConnected": pluggedIn])
}
var live = LiveEstimate()
func run(_ mA: Int, from start: Int, to end: Int, every step: Int = 1, percent: Int = 80) -> BatteryReading {
    var last = using(mA, percent: percent)
    for second in stride(from: start, through: end, by: step) {
        last = using(mA, percent: percent)
        live.update(&last, now: noon.addingTimeInterval(Double(second)))
    }
    return last
}
check("macOS's time at first", run(1000, from: 0, to: 10).minutesToEmpty == 200)
check("live time after 20 seconds", run(1000, from: 11, to: 60).minutesToEmpty == 190)
live.restart()
let switching = run(400, from: 61, to: 75)
check("estimating after Low Power changes", switching.minutesToEmpty == nil && switching.status(limit: 80) == "Estimating time remaining…"
      && MenuBarExtraItem.time.text(switching, limit: 80) == "–:––")
check("new time soon after", run(400, from: 76, to: 90).minutesToEmpty == 480)
check("works with the menu closed", run(400, from: 93, to: 150, every: 3).minutesToEmpty == 480)
check("a short burst doesn't take over", (300...480).contains(run(1500, from: 151, to: 165).minutesToEmpty ?? 0))
check("exact minutes in the last hour", run(3000, from: 166, to: 400, percent: 20).minutesToEmpty == 16)
check("estimating after sleep", run(400, from: 4000, to: 4005).minutesToEmpty == nil)
var charging = using(-2000, pluggedIn: true)
live.update(&charging, now: noon.addingTimeInterval(4006))
check("nothing to estimate while charging", charging.minutesToEmpty == 200)

func charging(_ percent: Int) -> BatteryReading {
    reading(["InstantAmperage": 900, "CurrentCapacity": percent, "AvgTimeToFull": 70, "ExternalConnected": true])
}
let everything = Set(MenuBarExtraItem.allCases)
check("limit reached while still charging a little", [80, 81].allSatisfy {
    charging($0).status(limit: 80) == "Charged to 80% Limit" && charging($0).finishTime(limit: 80) == nil
        && MenuBarExtraItem.time.text(charging($0), limit: 80) == nil
})
let stopped = reading(["InstantAmperage": 0, "CurrentCapacity": 80, "AvgTimeToFull": 70, "ExternalConnected": true])
check("no time in the menu bar at the limit", stopped.status(limit: 80) == "Charged to 80% Limit"
      && !MenuBarExtraItem.text(for: everything, stopped, limit: 80).contains(":"))
check("time shown before the limit", MenuBarExtraItem.time.text(charging(75), limit: 80) != nil)
check("time until full when macOS charges past the limit", charging(90).status(limit: 80) == "\(formatMinutes(70)) until full")
check("time until full without a limit", charging(80).status(limit: nil) == "\(formatMinutes(70)) until full")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
