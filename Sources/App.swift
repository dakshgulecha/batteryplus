import SwiftUI
import Charts

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--print") { printReading() } else { BatteryPlusApp.main() }
    }

    static func printReading() {
        guard var r = BatteryReading.current() else { print("No battery found"); return }
        if !CommandLine.arguments.contains("--slow"), let live = Sensors()?.read() { r.apply(live) }
        print("live=\(r.isLive) updated=\(Int(r.updated?.timeIntervalSince1970 ?? 0)) state=\(r.state) percent=\(r.percent ?? -1)")
        print("battery=\(formatWatts(r.batteryWatts)) perHour=\(String(format: "%.1f", r.percentPerHour ?? 0))%")
        print("rating=\(formatWatts(r.chargerRatingWatts)) limit=\(formatWatts(r.negotiatedWatts)) drawn=\(formatWatts(r.drawnWatts))")
        print("mac=\(formatWatts(r.macWatts)) usb=\(formatWatts(r.usbWatts))")
        for d in Energy.usbDevices() { print("usb=\(d.name) upTo=\(formatWatts(d.maxWatts))") }
        for app in Energy.topApps() { print("app=\(app.name) score=\(app.score) canQuit=\(Quit.target(for: app) != nil)") }
        print("to80=\(formatMinutes(r.minutesTo80)) to100=\(formatMinutes(r.minutesToFull))")
    }
}

@MainActor
final class MenuBarItem: ObservableObject {
    @Published private(set) var icon = IconState()
    @Published private(set) var text = ""
    @Published var isHandDrawn = UserDefaults.standard.bool(forKey: "handDrawnIcon")

    func update(_ r: BatteryReading?, showing chosen: Set<MenuBarExtraItem>, limit: Int?) {
        let new = IconState(percent: r?.percent, pluggedIn: r?.pluggedIn ?? false,
                            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        if new != icon { icon = new }
        let newText = MenuBarExtraItem.text(for: chosen, r, limit: limit)
        if newText != text { text = newText }
    }
}

@MainActor
final class Monitor: ObservableObject {
    var reading: BatteryReading?
    var history = History()
    var usbDevices: [USBDevice] = []
    @Published var apps: [AppEnergy]?
    @Published var confirming: String?
    @Published var quitting: Set<String> = []
    @Published var note: String?
    @Published private(set) var lowPowerLocked = false
    @Published private(set) var limitsLocked = false
    @Published var switchingPower = false
    @Published var chargingToFull = false
    @Published var showApps = UserDefaults.standard.object(forKey: "showApps") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showApps, forKey: "showApps") }
    }
    @Published var showDetails = UserDefaults.standard.object(forKey: "showDetails") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showDetails, forKey: "showDetails") }
    }
    @Published var showHealth = UserDefaults.standard.bool(forKey: "showHealth") {
        didSet { UserDefaults.standard.set(showHealth, forKey: "showHealth") }
    }
    @Published var showSettings = false
    @Published var handDrawnIcon = UserDefaults.standard.bool(forKey: "handDrawnIcon") {
        didSet {
            UserDefaults.standard.set(handDrawnIcon, forKey: "handDrawnIcon")
            menuBar.isHandDrawn = handDrawnIcon
        }
    }
    @Published var menuBarItems = MenuBarExtraItem.saved {
        didSet { MenuBarExtraItem.saved = menuBarItems; updateMenuBar() }
    }
    @Published private(set) var health: BatteryHealth?
    private var healthRead: Date?
    @Published var chosenLimit: Int?
    @Published var limitChoices: [Int] = []
    private var systemChoices: [Int] = []
    @Published var draggedLimit: Int?
    let slider = LimitSlider()
    @Published private(set) var caffeinated = false
    private let caffeinate = Caffeinate()
    var limit: Int? { chosenLimit.flatMap { $0 < 100 ? $0 : nil } }
    var brightness: Float = -1
    static let shared = Monitor()
    let menuBar = MenuBarItem()
    private let sensors = Sensors()
    private var timer: Timer?
    private var ticks = 0
    private var estimate = LiveEstimate()
    private var wasLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    init() {
        refresh()
        Task { await readLimit() }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var panelIsOpen: Bool {
        NSApplication.shared.windows.contains { window in
            window.identifier != Setup.windowID && window.frame.width >= 300 && window.occlusionState.contains(.visible)
        }
    }

    private func tick() {
        guard !slider.isGliding else { return }
        ticks += 1
        let open = panelIsOpen
        if !open, showSettings { showSettings = false }
        if open || ticks % 3 == 0 { refresh(redraw: open) }
        if ticks % (open ? 5 : 60) == 0 { Task { await readLimit() } }
    }

    func refresh(redraw: Bool = true) {
        if redraw { objectWillChange.send() }
        var new = BatteryReading.current()
        if let live = sensors?.read() { new?.apply(live) }
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        if isLowPower != wasLowPower {
            wasLowPower = isLowPower
            estimate.restart()
        }
        if new != nil { estimate.update(&new!) }
        reading = new
        if let new { history.add(new) }
        if chargingToFull, new?.pluggedIn != true || new?.state == .full { chargingToFull = false }
        updateMenuBar()
        syncSlider()
        let powerLocked = !Permission.allowsLowPower, lowerLocked = ChargeLimit.canGoLower && !Permission.allowsLimits
        if powerLocked != lowPowerLocked { lowPowerLocked = powerLocked }
        if lowerLocked != limitsLocked { limitsLocked = lowerLocked }
        if redraw {
            usbDevices = Energy.usbDevices()
            brightness = DisplayBrightness()
        }
    }

    private func updateMenuBar() {
        menuBar.update(reading, showing: menuBarItems, limit: activeLimit)
    }

    func readHealth() async {
        guard healthRead.map({ $0.timeIntervalSinceNow < -3600 }) ?? true,
              let found = await Task.detached(operation: { BatteryHealth.read() }).value else { return }
        await slider.settle()
        healthRead = .now
        health = found
    }

    var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    var activeLimit: Int? { chargingToFull ? nil : limit }
    var sliderLimit: Int? { chargingToFull ? 100 : chosenLimit }

    func toggleCaffeinate() {
        note = caffeinate.set(!caffeinated) ? nil : "macOS didn't change Caffeinate. Try again."
        caffeinated = caffeinate.isOn
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
    }

    func readLimit() async {
        let (found, choices) = await Task.detached {
            (Int(SystemChargeLimit()), SystemChargeLimitChoices().map(\.intValue))
        }.value
        await slider.settle()
        // macOS reports 100 while charging to full once, which isn't the saved limit.
        let new = chargingToFull && found == 100 ? chosenLimit : found > 0 ? found : nil
        if new != chosenLimit { chosenLimit = new }
        systemChoices = choices
        let all = ChargeLimit.choices(system: choices, canGoLower: ChargeLimit.canGoLower)
        if all != limitChoices { limitChoices = all }
        syncSlider()
    }

    private func syncSlider() {
        if let limit = draggedLimit ?? sliderLimit {
            slider.move(to: limit, animated: panelIsOpen)
        }
    }

    func dragLimit(to position: Double) {
        if NSApplication.shared.currentEvent?.type == .keyDown {
            stepLimit(by: position > slider.position ? 1 : -1)
            return
        }
        slider.drag(to: position)
        let nearest = ChargeLimit.nearest(to: position, in: limitChoices)
        if draggedLimit != nearest { draggedLimit = nearest }
        if !slider.isDragging { applyLimit() }
    }

    func stepLimit(by change: Int) {
        guard let limit = draggedLimit ?? sliderLimit, let step = limitChoices.firstIndex(of: limit),
              limitChoices.indices.contains(step + change) else { return }
        draggedLimit = limitChoices[step + change]
        applyLimit()
    }

    func editingLimit(_ editing: Bool) {
        if editing {
            slider.startDragging()
        } else {
            slider.stopDragging()
            applyLimit()
        }
    }

    private func applyLimit() {
        syncSlider()
        guard let limit = draggedLimit else { return }
        guard limit != sliderLimit else { draggedLimit = nil; return }
        note = nil
        let needsHelper = !systemChoices.contains(limit)
        if needsHelper, !Permission.allowsLimits {
            draggedLimit = nil
            syncSlider()
            Setup.shared.show(for: .limits) {
                self.draggedLimit = limit
                self.applyLimit()
            }
            return
        }
        Task {
            let changed = await Task.detached {
                needsHelper ? ChargeLimit.setWithHelper(limit) : SetSystemChargeLimit(Int32(limit))
            }.value
            await slider.settle()
            if changed {
                chargingToFull = false
            } else {
                note = "macOS didn't change the charge limit. You can set it in Battery Settings."
            }
            await readLimit()
            if !slider.isDragging, draggedLimit == limit { draggedLimit = nil }
            syncSlider()
        }
    }

    func chargeToFull() {
        note = nil
        Task {
            if await Task.detached(operation: { ChargeToFullNow() }).value {
                chargingToFull = true
                syncSlider()
            } else {
                note = "macOS didn't let Battery+ do this. You can do it from macOS's own battery menu."
            }
        }
    }

    func toggleLowPower() {
        let target = !lowPower
        note = nil
        switchingPower = true
        Task {
            if Permission.allowsLowPower, await Task.detached(operation: { LowPower.set(target) }).value {
                for _ in 0..<10 where lowPower != target { try? await Task.sleep(for: .seconds(0.3)) }
                if lowPower != target { note = "Low Power Mode wasn't changed." }
            } else {
                Setup.shared.show(for: .lowPower) {
                    if self.lowPower != target { self.toggleLowPower() }
                }
            }
            switchingPower = false
            refresh()
        }
    }

    func quit(_ app: AppEnergy) {
        guard let target = Quit.target(for: app) else { return }
        quitting.insert(app.name)
        target.terminate()
        Task {
            try? await Task.sleep(for: .seconds(6))
            if target.isTerminated { apps?.removeAll { $0.name == app.name } }
            quitting.remove(app.name)
        }
    }

    func watchApps() async {
        refresh()
        while !Task.isCancelled {
            if panelIsOpen { await readHealth() }
            if panelIsOpen, showApps {
                let found = await Task.detached(priority: .utility) { Energy.topApps() }.value
                await slider.settle()
                apps = found
            }
            try? await Task.sleep(for: .seconds(panelIsOpen && showApps ? 8 : 0.5))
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
            MenuBarLabel(item: monitor.menuBar)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var item: MenuBarItem
    // Makes the space after the battery match the space between the labels.
    static let gap: CGFloat = 6

    var body: some View {
        HStack {
            Image(nsImage: item.icon.image(handDrawn: item.isHandDrawn, gap: item.text.isEmpty ? 0 : Self.gap))
                .accessibilityLabel(item.icon.description)
            if !item.text.isEmpty { Text(item.text).monospacedDigit() }
        }
    }
}

// As tall as the menu needs, up to what fits on the screen. A plain ScrollView collapses in a menu bar window.
struct FitHeight: Layout {
    let tallest: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(ProposedViewSize(width: Panel.width, height: nil))
        return CGSize(width: Panel.width, height: min(size.height, tallest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct Panel: View {
    static let width = 320.0
    @ObservedObject var monitor: Monitor
    var tallest = (NSScreen.main?.visibleFrame.height ?? 800) - 20

    var body: some View {
        FitHeight(tallest: tallest) {
            ScrollView { page }.scrollBounceBehavior(.basedOnSize)
        }
        .task { await monitor.watchApps() }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 10) {
            if monitor.showSettings { settings } else { menu }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: Self.width)
    }

    @ViewBuilder
    private var menu: some View {
        if let r = monitor.reading {
            header(r)
            chargeToFull(r)
            Divider()
            energyMode
            Divider()
            appRows
            Divider()
            details(r)
            Divider()
            healthRows(r)
            chargeLimit
        } else {
            Text("No battery found on this Mac.")
        }
        if let note = monitor.note {
            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Divider()
        HStack(spacing: 16) {
            menuButton("Settings") { monitor.showSettings = true }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        if let r = monitor.reading, !r.isLive, let date = r.updated {
            Text("Reading from \(date, format: .dateTime.hour().minute().second())")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func header(_ r: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Battery").menuHeading()
                Spacer()
                Text(r.percent.map { "\($0)%" } ?? "–").menuHeading()
            }
            Text("Power Source: \(r.pluggedIn ? "Power Adapter" : "Battery")").foregroundStyle(.secondary)
            Text(status(r)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 30)
        }
        .overlay(alignment: .bottomTrailing) { CaffeinateButton(monitor: monitor) }
        .zIndex(1)
    }

    private func status(_ r: BatteryReading) -> String {
        let text = r.status(limit: monitor.activeLimit)
        if let finish = r.finishTime(limit: monitor.activeLimit) { return "\(text), at \(formatClock(finish))" }
        if let minutes = r.minutesUntilDrained(limit: monitor.activeLimit) {
            return "\(text), at \(formatClock(.now.addingTimeInterval(Double(minutes) * 60)))"
        }
        if let empty = r.emptyTime() { return "\(text), until \(formatClock(empty))" }
        return text
    }

    private func arrival(_ minutes: Int?, prefix: String = "") -> String {
        guard let minutes else { return "–" }
        return "\(prefix)\(formatMinutes(minutes)), at \(formatClock(.now.addingTimeInterval(Double(minutes) * 60)))"
    }

    @ViewBuilder
    private func chargeToFull(_ r: BatteryReading) -> some View {
        if r.pluggedIn, monitor.activeLimit != nil, r.state != .full {
            Divider()
            menuButton("Charge to Full Now") { monitor.chargeToFull() }
        }
    }

    @ViewBuilder
    private var chargeLimit: some View {
        if let current = monitor.sliderLimit, monitor.limitChoices.count > 1 {
            Divider()
            ChargeLimitSection(monitor: monitor, slider: monitor.slider, current: current)
        }
    }

    private var energyMode: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Energy Mode").menuHeading()
            Button { monitor.toggleLowPower() } label: {
                HStack {
                    Image(systemName: "battery.25percent")
                        .foregroundStyle(monitor.lowPower ? Color.black : Color.secondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(monitor.lowPower ? Color.yellow : Color.secondary.opacity(0.2)))
                    Text("Low Power")
                    Spacer()
                    if monitor.switchingPower {
                        ProgressView().controlSize(.small)
                    } else if monitor.lowPowerLocked {
                        PasswordNote("Password once")
                    }
                }
                .contentShape(Rectangle())
            }
            .menuRow()
            .disabled(monitor.switchingPower)
            .accessibilityValue(monitor.lowPower ? "On" : "Off")
        }
    }

    private func menuButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .menuRow()
    }

    @ViewBuilder
    private func details(_ r: BatteryReading) -> some View {
        sectionButton("Charging Speed", summary: speed(r), isOpen: monitor.showDetails) { monitor.showDetails.toggle() }
        if monitor.showDetails {
            graph
            VStack(spacing: 6) {
                powerRows(r)
                timeRows(r)
            }
            if !monitor.usbDevices.isEmpty {
                Divider()
                usbRows(r)
            }
        }
    }

    private func speed(_ r: BatteryReading) -> String {
        switch r.state {
        case .charging, .draining:
            let rate = r.percentPerHour.map { String(format: "%+.0f%% per hour", $0) } ?? "–"
            return "\(formatWatts(r.batteryWatts.map(abs))), \(rate)"
        default: return "Not charging"
        }
    }

    private var graph: some View {
        let samples = monitor.history.plotted()
        let end = max(samples.last?.date ?? .now, .now)
        let start = min(samples.first?.date ?? end, end.addingTimeInterval(-300))
        let low = min(0, samples.map(\.watts).min() ?? 0)
        let high = max(10, samples.map(\.watts).max() ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Watts into battery").font(.caption).foregroundStyle(.secondary)
            Chart {
                RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary.opacity(0.5)).lineStyle(.init(lineWidth: 1))
                ForEach(samples) { s in
                    LineMark(x: .value("Time", s.date), y: .value("Watts", s.watts),
                             series: .value("Segment", s.segment))
                        .foregroundStyle(.green)
                        .lineStyle(.init(lineWidth: 2))
                }
                if let last = samples.last {
                    PointMark(x: .value("Time", last.date), y: .value("Watts", last.watts))
                        .foregroundStyle(.green).symbolSize(36)
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: (low * 1.15)...(high * 1.15))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 100)
            .accessibilityLabel("Graph of watts into the battery over time")
        }
    }

    @ViewBuilder
    private func powerRows(_ r: BatteryReading) -> some View {
        if r.pluggedIn {
            row("Charger's maximum", formatWatts(r.chargerRatingWatts, digits: 0))
            row("Limit agreed with Mac", formatWatts(r.negotiatedWatts, digits: 0))
            row("Drawn from charger", formatWatts(r.drawnWatts))
        }
        row("Running the Mac", formatWatts(r.macWatts))
        if let usb = r.usbWatts, usb >= 0.5 {
            row("Powering USB devices", formatWatts(usb))
        }
        row(r.state == .draining ? "Out of battery" : "Into battery",
            formatWatts(r.state == .draining ? r.batteryWatts.map(abs) : r.batteryWatts))
    }

    @ViewBuilder
    private func timeRows(_ r: BatteryReading) -> some View {
        if let limit = monitor.activeLimit, let minutes = r.minutesUntilDrained(limit: limit) {
            row("To \(limit)%", arrival(minutes, prefix: "about "))
        } else if r.state == .draining {
            let left = formatMinutes(r.minutesToEmpty)
            row("Time left", r.emptyTime().map { "\(left), until \(formatClock($0))" } ?? (r.pluggedIn ? left : "Estimating…"))
        } else {
            let target = monitor.activeLimit ?? 80
            let reached = (r.percent ?? 0) >= target
            row("To \(target)%", reached ? "Reached" : arrival(r.minutes(to: target), prefix: "about "))
            if monitor.activeLimit == nil {
                row("To 100%", r.state == .full ? "Reached" : arrival(r.state == .charging ? r.minutesToFull : nil))
            }
        }
    }

    @ViewBuilder
    private func healthRows(_ r: BatteryReading) -> some View {
        let capacity = monitor.health?.maximumCapacity, temperature = r.celsius.map { formatTemperature($0) }
        sectionButton("Battery Health", summary: [capacity, temperature].compactMap { $0 }.joined(separator: ", "),
                      isOpen: monitor.showHealth) { monitor.showHealth.toggle() }
        if monitor.showHealth {
            VStack(spacing: 6) {
                row("Maximum capacity", capacity ?? "–")
                if let now = r.capacityNow(health: monitor.health?.maximumPercent), let new = r.designMAh,
                   let charge = r.chargeNow(health: monitor.health?.maximumPercent) {
                    row("Charged right now", "\(charge) mAh")
                    row("Current max / when new", "\(now) / \(new) mAh")
                }
                row("Charge cycles", r.cycles.map { cycles in r.ratedCycles.map { "\(cycles) of \($0)" } ?? "\(cycles)" } ?? "–")
                row("Condition", monitor.health?.condition ?? "–")
                row("Temperature", temperature ?? "–")
            }
        }
    }

    @ViewBuilder
    private var settings: some View {
        Button { monitor.showSettings = false } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").font(.caption).foregroundStyle(.secondary)
                Text("Settings").menuHeading()
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .menuRow()
        .accessibilityLabel("Back to the menu")
        Divider()
        VStack(alignment: .leading, spacing: 6) {
            Text("Show in Menu Bar").menuHeading()
            ForEach(MenuBarExtraItem.allCases) { item in
                let isOn = monitor.menuBarItems.contains(item)
                Button { monitor.menuBarItems.formSymmetricDifference([item]) } label: {
                    HStack {
                        Text(item.title)
                        Spacer()
                        Image(systemName: "checkmark").fontWeight(.semibold).opacity(isOn ? 1 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .menuRow()
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            Text("Battery Icon").menuHeading()
            HStack(spacing: 8) {
                iconChoice("Clean", handDrawn: false)
                iconChoice("Hand-drawn", handDrawn: true)
            }
        }
        Divider()
        menuButton("macOS Battery Settings…") { monitor.openSettings() }
    }

    private func iconChoice(_ title: String, handDrawn: Bool) -> some View {
        let isChosen = monitor.handDrawnIcon == handDrawn
        return Button { monitor.handDrawnIcon = handDrawn } label: {
            VStack(spacing: 7) {
                Image(nsImage: monitor.menuBar.icon.image(handDrawn: handDrawn)).frame(height: 18)
                Text(title).foregroundStyle(isChosen ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(isChosen ? 0.7 : 0.15), lineWidth: isChosen ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) battery icon")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func sectionButton(_ title: String, summary: String, isOpen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).menuHeading()
                Spacer()
                Text(summary).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuRow()
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
    }

    private var appRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { monitor.showApps.toggle() } label: {
                HStack {
                    Text("Using Energy").menuHeading()
                    Spacer()
                    if monitor.showApps { Text("Energy score").font(.caption).foregroundStyle(.secondary) }
                    Image(systemName: monitor.showApps ? "chevron.down" : "chevron.right")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .menuRow()
            .help("macOS's relative score for each app. It is not in watts.")
            .accessibilityValue(monitor.showApps ? "Expanded" : "Collapsed")
            if monitor.caffeinated {
                Label("Caffeinate is on: the Mac will not go to sleep", systemImage: "cup.and.saucer.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if monitor.showApps { appList }
        }
    }

    @ViewBuilder
    private var appList: some View {
        if monitor.brightness >= 0.5 {
            Label("Display Brightness", systemImage: "sun.max.fill").foregroundStyle(.secondary)
        }
        if let apps = monitor.apps {
            if apps.isEmpty { Text("Nothing significant").foregroundStyle(.secondary) }
            ForEach(apps) { appRow($0) }
        } else {
            Text("Checking what’s using the most battery…").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func appRow(_ app: AppEnergy) -> some View {
        if monitor.quitting.contains(app.name) {
            row(app.name, "Quitting…")
        } else if monitor.confirming == app.name {
            HStack {
                Text("Quit \(app.name)?").lineLimit(1)
                Spacer()
                Button("Cancel") { monitor.confirming = nil }
                Button("Quit") { monitor.confirming = nil; monitor.quit(app) }
            }
            .controlSize(.small)
        } else {
            let value = row(app.name, String(format: "%.0f", app.score))
            if Quit.target(for: app) != nil {
                Button { monitor.confirming = app.name } label: {
                    HStack(spacing: 8) {
                        value
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                .menuRow()
                .help("Quit \(app.name)").accessibilityLabel("Quit \(app.name)")
            } else {
                HStack(spacing: 8) {
                    value
                    Image(systemName: "xmark.circle.fill").hidden()
                }
            }
        }
    }

    private func usbRows(_ r: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("USB Devices").menuHeading()
                Spacer()
                Text("Can take up to").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(monitor.usbDevices) { row($0.name, formatWatts($0.maxWatts)) }
            Text((r.usbWatts ?? 0) >= 0.5 ? "Powered by your Mac. Unplug a device to stop it."
                                          : "Not powered by your Mac right now.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).lineLimit(1).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .accessibilityElement(children: .combine)
    }
}
