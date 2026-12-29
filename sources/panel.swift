import SwiftUI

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
            if monitor.show_settings {
                SettingsPage(monitor: monitor)
            } else {
                menu
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: Self.width)
    }

    @ViewBuilder
    private var menu: some View {
        if let reading = monitor.reading {
            header(reading)
            chargeToFull(reading)
            Divider()
            energy_mode
            Divider()
            app_rows
            Divider()
            details(reading)
            Divider()
            health(reading)
            charge_limit
        } else {
            Text("No battery found on this Mac.")
        }
        if let note = monitor.note {
            Text(note).menuNote().fixedSize(horizontal: false, vertical: true)
        }
        Divider()
        HStack(spacing: 16) {
            MenuButton("Settings") { monitor.show_settings = true }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        if let reading = monitor.reading, !reading.is_live, let date = reading.updated {
            Text("Reading from \(date, format: .dateTime.hour().minute().second())").menuNote()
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

    private func sectionButton(
        _ title: String,
        summary: String,
        font: Font? = nil,
        is_open: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title).menuHeading()
                Spacer()
                Text(summary).font(font).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: is_open ? "chevron.down" : "chevron.right").menuNote()
            }
            .contentShape(Rectangle())
        }
        .menuRow()
        .accessibilityValue(is_open ? "Expanded" : "Collapsed")
    }
}

// Battery level, status and limit.
extension Panel {
    private func header(_ reading: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Battery").menuHeading()
                Spacer()
                Text(reading.percent.map { "\($0)%" } ?? "–").menuHeading()
            }
            Text("Power Source: \(reading.plugged_in ? "Power Adapter" : "Battery")")
                .foregroundStyle(.secondary)
            Text(status(reading))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 30)
        }
        .overlay(alignment: .bottomTrailing) { CaffeinateButton(monitor: monitor) }
        .zIndex(1)
    }

    private func status(_ reading: BatteryReading) -> String {
        let limit = monitor.active_limit
        let status = reading.status(limit: limit)

        if let finish = reading.finishTime(limit: limit) {
            return "\(status), at \(formatClock(finish))"
        }
        if let minutes = reading.minutesUntilDrained(limit: limit) {
            return "\(status), at \(formatClock(in: minutes))"
        }
        if let empty = reading.emptyTime() {
            return "\(status), until \(formatClock(empty))"
        }
        return status
    }

    @ViewBuilder
    private func chargeToFull(_ reading: BatteryReading) -> some View {
        if reading.plugged_in, monitor.active_limit != nil, reading.state != .full {
            Divider()
            MenuButton("Charge to Full Now") { monitor.chargeToFull() }
        }
    }

    @ViewBuilder
    private var charge_limit: some View {
        if let current = monitor.slider_limit, monitor.limit_choices.count > 1 {
            Divider()
            ChargeLimitSection(monitor: monitor, slider: monitor.slider, current: current).zIndex(1)
        }
    }

    private var energy_mode: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Energy Mode").menuHeading()
            Button {
                monitor.toggleLowPower()
            } label: {
                HStack {
                    Image(systemName: "battery.25percent")
                        .foregroundStyle(monitor.low_power ? Color.black : Color.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            monitor.low_power ? Color.yellow : Color.secondary.opacity(0.2),
                            in: Circle()
                        )
                    Text("Low Power")
                    Spacer()
                    if monitor.switching_power {
                        ProgressView().controlSize(.small)
                    } else if monitor.low_power_locked {
                        PasswordNote("Password once")
                    }
                }
                .contentShape(Rectangle())
            }
            .menuRow()
            .disabled(monitor.switching_power)
            .accessibilityValue(monitor.low_power ? "On" : "Off")
        }
    }
}

// Charging speed, times, USB devices and battery health.
extension Panel {
    @ViewBuilder
    private func details(_ reading: BatteryReading) -> some View {
        sectionButton("Charging Speed", summary: speed(reading), is_open: monitor.show_details) {
            monitor.show_details.toggle()
        }
        if monitor.show_details {
            PowerGraph(samples: monitor.history.plotted())
            VStack(spacing: 6) {
                powerRows(reading)
                timeRows(reading)
            }
            if !monitor.usb_devices.isEmpty {
                Divider()
                usbRows(reading)
            }
        }
    }

    private func speed(_ reading: BatteryReading) -> String {
        guard reading.state == .charging || reading.state == .draining else { return "Not charging" }
        let rate = reading.percent_per_hour.map { String(format: "%+.0f%% per hour", $0) } ?? "–"
        return "\(formatWatts(reading.battery_watts.map(abs))), \(rate)"
    }

    @ViewBuilder
    private func powerRows(_ reading: BatteryReading) -> some View {
        if reading.plugged_in {
            row("Charger's maximum", formatWatts(reading.charger_rating_watts, digits: 0))
            row("Limit agreed with Mac", formatWatts(reading.negotiated_watts, digits: 0))
            row("Drawn from charger", formatWatts(reading.drawn_watts))
        }
        row("Running the Mac", formatWatts(reading.mac_watts))
        if let usb_watts = reading.usb_watts, usb_watts >= 0.5 {
            row("Powering USB devices", formatWatts(usb_watts))
        }
        if reading.state == .draining {
            row("Out of battery", formatWatts(reading.battery_watts.map(abs)))
        } else {
            row("Into battery", formatWatts(reading.battery_watts))
        }
    }

    @ViewBuilder
    private func timeRows(_ reading: BatteryReading) -> some View {
        if let limit = monitor.active_limit, let minutes = reading.minutesUntilDrained(limit: limit) {
            row("To \(limit)%", "about \(arrival(minutes))")
        } else if reading.state == .draining {
            row("Time left", timeLeft(reading))
        } else {
            let target = monitor.active_limit ?? 80
            row("To \(target)%", timeTo(target, reading))
            if monitor.active_limit == nil {
                row("To 100%", timeToFull(reading))
            }
        }
    }

    private func timeLeft(_ reading: BatteryReading) -> String {
        let left = formatMinutes(reading.minutes_to_empty)
        if let empty = reading.emptyTime() {
            return "\(left), until \(formatClock(empty))"
        }
        return reading.plugged_in ? left : "Estimating…"
    }

    private func timeTo(_ target: Int, _ reading: BatteryReading) -> String {
        if (reading.percent ?? 0) >= target {
            return "Reached"
        }
        return reading.minutes(to: target).map { "about \(arrival($0))" } ?? "–"
    }

    private func timeToFull(_ reading: BatteryReading) -> String {
        switch reading.state {
        case .full: return "Reached"
        case .charging: return reading.minutes_to_full.map(arrival) ?? "–"
        default: return "–"
        }
    }

    private func arrival(_ minutes: Int) -> String {
        "\(formatMinutes(minutes)), at \(formatClock(in: minutes))"
    }

    private func usbRows(_ reading: BatteryReading) -> some View {
        let is_powering = (reading.usb_watts ?? 0) >= 0.5
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("USB Devices").menuHeading()
                Spacer()
                Text("Can take up to").menuNote()
            }
            ForEach(monitor.usb_devices) { row($0.name, formatWatts($0.max_watts)) }
            Text(
                is_powering
                    ? "Powered by your Mac. Unplug a device to stop it."
                    : "Not powered by your Mac right now."
            )
            .menuNote()
        }
    }

    @ViewBuilder
    private func health(_ reading: BatteryReading) -> some View {
        let capacity = monitor.health?.maximum_capacity
        let temperature = reading.celsius.map { formatTemperature($0) }
        let summary = [capacity, temperature].compactMap { $0 }.joined(separator: ", ")

        sectionButton("Battery Health", summary: summary, is_open: monitor.show_health) {
            monitor.show_health.toggle()
        }
        if monitor.show_health {
            VStack(spacing: 6) {
                row("Maximum capacity", capacity ?? "–")
                capacityRows(reading)
                row("Charge cycles", cycles(reading))
                row("Condition", monitor.health?.condition ?? "–")
                row("Temperature", temperature ?? "–")
            }
        }
    }

    @ViewBuilder
    private func capacityRows(_ reading: BatteryReading) -> some View {
        let health = monitor.health?.maximum_percent
        if let charge = reading.chargeNow(health: health),
            let capacity = reading.capacityNow(health: health),
            let new_capacity = reading.design_mah
        {
            row("Charged right now", "\(charge) mAh")
            row("Current max / when new", "\(capacity) / \(new_capacity) mAh")
        }
    }

    private func cycles(_ reading: BatteryReading) -> String {
        guard let cycles = reading.cycles else { return "–" }
        return reading.rated_cycles.map { "\(cycles) of \($0)" } ?? "\(cycles)"
    }
}

// Apps using energy, and quitting them.
extension Panel {
    private var app_rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionButton(
                "Using Energy",
                summary: monitor.show_apps ? "Energy score" : "",
                font: .caption,
                is_open: monitor.show_apps
            ) {
                monitor.show_apps.toggle()
            }
            .help("macOS's relative score for each app. It is not in watts.")
            if monitor.caffeinated {
                Label("Caffeinate is on: the Mac will not go to sleep", systemImage: "cup.and.saucer.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if monitor.show_apps {
                app_list
            }
        }
    }

    @ViewBuilder
    private var app_list: some View {
        if monitor.brightness >= 0.5 {
            Label("Display Brightness", systemImage: "sun.max.fill").foregroundStyle(.secondary)
        }
        if let apps = monitor.apps {
            if apps.isEmpty {
                Text("Nothing significant").foregroundStyle(.secondary)
            }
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
            confirmQuit(app)
        } else if Quit.target(for: app) != nil {
            Button {
                monitor.confirming = app.name
            } label: {
                appScore(app)
            }
            .menuRow()
            .help("Quit \(app.name)")
            .accessibilityLabel("Quit \(app.name)")
        } else {
            appScore(app, can_quit: false)
        }
    }

    private func appScore(_ app: AppEnergy, can_quit: Bool = true) -> some View {
        HStack(spacing: 8) {
            row(app.name, String(format: "%.0f", app.score))
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
                .opacity(can_quit ? 1 : 0)
                .accessibilityHidden(!can_quit)
        }
    }

    private func confirmQuit(_ app: AppEnergy) -> some View {
        HStack {
            Text("Quit \(app.name)?").lineLimit(1)
            Spacer()
            Button("Cancel") { monitor.confirming = nil }
            Button("Quit") {
                monitor.confirming = nil
                monitor.quit(app)
            }
        }
        .controlSize(.small)
    }
}

// As tall as the menu needs, up to what fits on the screen.
// A plain ScrollView collapses in a menu bar window.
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
