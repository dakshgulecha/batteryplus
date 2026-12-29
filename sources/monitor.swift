import SwiftUI

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()

    var reading: BatteryReading?
    var history = History()
    var usb_devices: [USBDevice] = []
    var brightness: Float = -1
    @Published private(set) var health: BatteryHealth?
    @Published private(set) var caffeinated = false
    @Published var note: String?

    // Apps
    @Published var apps: [AppEnergy]?
    @Published var confirming: String?
    @Published var quitting: Set<String> = []

    // Low Power Mode and the charge limit
    @Published private(set) var low_power_locked = false
    @Published private(set) var limits_locked = false
    @Published var switching_power = false
    @Published var charging_to_full = false
    @Published var chosen_limit: Int?
    @Published var dragged_limit: Int?
    @Published var limit_choices: [Int] = []
    let slider = LimitSlider()

    // What's open in the menu
    @AppStorage("showApps") var show_apps = true
    @AppStorage("showDetails") var show_details = true
    @AppStorage("showHealth") var show_health = false
    @Published var show_settings = false

    // Settings
    @Published var hand_drawn_icon = UserDefaults.standard.bool(forKey: "handDrawnIcon") {
        didSet {
            UserDefaults.standard.set(hand_drawn_icon, forKey: "handDrawnIcon")
            menu_bar.is_hand_drawn = hand_drawn_icon
        }
    }
    @Published var menu_bar_items = MenuBarExtraItem.saved {
        didSet {
            MenuBarExtraItem.saved = menu_bar_items
            updateMenuBar()
        }
    }
    let menu_bar = MenuBarItem()
    private(set) lazy var hover = MenuBarHover(item: menu_bar)

    private let sensors = Sensors()
    private let caffeinate = Caffeinate()
    private var estimate = LiveEstimate()
    private var was_low_power = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var system_choices: [Int] = []
    private var health_read: Date?
    private var timer: Timer?
    private var ticks = 0

    init() {
        refresh()
        Task { await readLimit() }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    var low_power: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    var limit: Int? { chosen_limit.flatMap { $0 < 100 ? $0 : nil } }
    var active_limit: Int? { charging_to_full ? nil : limit }
    var slider_limit: Int? { charging_to_full ? 100 : chosen_limit }

    private var panel_is_open: Bool {
        NSApplication.shared.windows.contains { window in
            window.identifier != Setup.window_id && window.frame.width >= 300
                && window.occlusionState.contains(.visible)
        }
    }

    private func tick() {
        guard !slider.is_gliding else { return }
        ticks += 1
        hover.attach()
        let open = panel_is_open
        if !open, show_settings {
            show_settings = false
        }
        // Less often while the menu is closed, to save power.
        if open || ticks % 3 == 0 {
            refresh(redraw: open)
        }
        if ticks % (open ? 5 : 60) == 0 {
            Task { await readLimit() }
        }
    }

    func refresh(redraw: Bool = true) {
        if redraw {
            objectWillChange.send()
        }
        var new = BatteryReading.current()
        if let live = sensors?.read() {
            new?.apply(live)
        }
        if low_power != was_low_power {
            was_low_power = low_power
            estimate.restart()
        }
        if new != nil {
            estimate.update(&new!)
        }
        reading = new
        if let new {
            history.add(new)
        }
        if charging_to_full, new?.plugged_in != true || new?.state == .full {
            charging_to_full = false
        }
        updateMenuBar()
        syncSlider()
        change(\.low_power_locked, to: !Permission.allows_low_power)
        change(\.limits_locked, to: ChargeLimit.can_go_lower && !Permission.allows_limits)
        if redraw {
            usb_devices = Energy.usbDevices()
            brightness = DisplayBrightness()
        }
    }

    // Setting a value redraws the menu even if it's the same, so this only sets new ones.
    private func change<Value: Equatable>(
        _ property: ReferenceWritableKeyPath<Monitor, Value>,
        to value: Value
    ) {
        if self[keyPath: property] != value {
            self[keyPath: property] = value
        }
    }

    private func updateMenuBar() {
        menu_bar.update(reading, showing: menu_bar_items, limit: active_limit)
    }

    func readHealth() async {
        guard health_read.map({ $0.timeIntervalSinceNow < -3600 }) ?? true,
            let found = await Task.detached(operation: { BatteryHealth.read() }).value
        else { return }
        await slider.settle()
        health_read = .now
        health = found
    }

    func toggleCaffeinate() {
        note = caffeinate.set(!caffeinated) ? nil : "macOS didn't change Caffeinate. Try again."
        caffeinated = caffeinate.is_on
    }

    func openSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!
        )
    }

    func readLimit() async {
        let (found, choices) = await Task.detached {
            (Int(SystemChargeLimit()), SystemChargeLimitChoices().map(\.intValue))
        }.value
        await slider.settle()
        // macOS reports 100 while charging to full once, which isn't the saved limit.
        if !(charging_to_full && found == 100) {
            change(\.chosen_limit, to: found > 0 ? found : nil)
        }
        system_choices = choices
        change(
            \.limit_choices,
            to: ChargeLimit.choices(system: choices, can_go_lower: ChargeLimit.can_go_lower)
        )
        syncSlider()
    }

    private func syncSlider() {
        if let limit = dragged_limit ?? slider_limit {
            slider.move(to: limit, animated: panel_is_open)
        }
    }

    func dragLimit(to position: Double) {
        if NSApplication.shared.currentEvent?.type == .keyDown {
            stepLimit(by: position > slider.position ? 1 : -1)
            return
        }
        slider.drag(to: position)
        change(\.dragged_limit, to: ChargeLimit.nearest(to: position, in: limit_choices))
        if !slider.is_dragging {
            applyLimit()
        }
    }

    func stepLimit(by change: Int) {
        guard let limit = dragged_limit ?? slider_limit, let step = limit_choices.firstIndex(of: limit),
            limit_choices.indices.contains(step + change)
        else { return }
        dragged_limit = limit_choices[step + change]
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
        guard let limit = dragged_limit else { return }
        guard limit != slider_limit else {
            dragged_limit = nil
            return
        }
        note = nil
        let needs_helper = !system_choices.contains(limit)
        if needs_helper, !Permission.allows_limits {
            dragged_limit = nil
            syncSlider()
            Setup.shared.show(for: .limits) {
                self.dragged_limit = limit
                self.applyLimit()
            }
            return
        }
        Task {
            let changed = await Task.detached {
                needs_helper ? ChargeLimit.setWithHelper(limit) : SetSystemChargeLimit(Int32(limit))
            }.value
            await slider.settle()
            if changed {
                charging_to_full = false
            } else {
                note = "macOS didn't change the charge limit. You can set it in Battery Settings."
            }
            await readLimit()
            if !slider.is_dragging, dragged_limit == limit {
                dragged_limit = nil
            }
            syncSlider()
        }
    }

    func chargeToFull() {
        note = nil
        Task {
            if await Task.detached(operation: { ChargeToFullNow() }).value {
                charging_to_full = true
                syncSlider()
            } else {
                note = "macOS didn't let Battery+ do this. You can do it from macOS's own battery menu."
            }
        }
    }

    func toggleLowPower() {
        let target = !low_power
        note = nil
        switching_power = true
        Task {
            if Permission.allows_low_power, await Task.detached(operation: { LowPower.set(target) }).value {
                for _ in 0..<10 where low_power != target {
                    try? await Task.sleep(for: .seconds(0.3))
                }
                if low_power != target {
                    note = "Low Power Mode wasn't changed."
                }
            } else {
                Setup.shared.show(for: .lowPower) {
                    if self.low_power != target {
                        self.toggleLowPower()
                    }
                }
            }
            switching_power = false
            refresh()
        }
    }

    func quit(_ app: AppEnergy) {
        guard let target = Quit.target(for: app) else { return }
        quitting.insert(app.name)
        target.terminate()
        Task {
            try? await Task.sleep(for: .seconds(6))
            if target.isTerminated {
                apps?.removeAll { $0.name == app.name }
            }
            quitting.remove(app.name)
        }
    }

    func watchApps() async {
        refresh()
        while !Task.isCancelled {
            if panel_is_open {
                await readHealth()
            }
            if panel_is_open, show_apps {
                let found = await Task.detached(priority: .utility) { Energy.topApps() }.value
                await slider.settle()
                apps = found
            }
            try? await Task.sleep(for: .seconds(panel_is_open && show_apps ? 8 : 0.5))
        }
    }
}
