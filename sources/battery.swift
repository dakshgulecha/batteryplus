import Foundation
import IOKit

enum PowerState { case charging, draining, paused, full, unknown }

struct BatteryReading {
    var updated: Date?
    var is_live = false
    var percent: Int?
    var milliamps: Int?
    var millivolts: Int?
    var current_mah: Int?
    var max_mah: Int?
    var design_mah: Int?
    var plugged_in = false
    var fully_charged = false
    var minutes_to_full: Int?
    var minutes_to_empty: Int?
    var empty_at: Date?
    var charger_rating_watts: Double?
    var negotiated_watts: Double?
    var drawn_watts: Double?
    var system_watts: Double?
    var usb_watts: Double?
    var cycles: Int?
    var rated_cycles: Int?
    var celsius: Double?

    init(_ properties: [String: Any]) {
        // int64Value keeps the sign: a draining current is stored as a huge unsigned number.
        func int(_ source: [String: Any], _ key: String) -> Int? {
            (source[key] as? NSNumber).map { Int($0.int64Value) }
        }
        func minutes(_ key: String) -> Int? {
            int(properties, key).flatMap { $0 > 0 && $0 < 65535 ? $0 : nil }
        }
        func watts(_ source: [String: Any], _ key: String) -> Double? {
            int(source, key).map { Double($0) / 1000 }
        }
        let battery = properties["BatteryData"] as? [String: Any] ?? [:]
        let telemetry = properties["PowerTelemetryData"] as? [String: Any] ?? [:]
        let distribution = properties["PowerDistribution"] as? [String: Any] ?? [:]
        let adapter = properties["AdapterDetails"] as? [String: Any] ?? [:]

        updated = int(properties, "UpdateTime").map { Date(timeIntervalSince1970: Double($0)) }
        percent = int(properties, "CurrentCapacity")
        milliamps = int(properties, "InstantAmperage") ?? int(properties, "Amperage")
        millivolts = int(properties, "Voltage")
        current_mah = int(properties, "AppleRawCurrentCapacity") ?? int(battery, "AppleRawCurrentCapacity")
        max_mah = int(properties, "AppleRawMaxCapacity") ?? int(battery, "AppleRawMaxCapacity")
        design_mah = int(properties, "DesignCapacity") ?? int(battery, "DesignCapacity")
        plugged_in = (properties["ExternalConnected"] as? NSNumber)?.boolValue ?? false
        fully_charged = (properties["FullyCharged"] as? NSNumber)?.boolValue ?? false
        cycles = int(properties, "CycleCount")
        rated_cycles = int(properties, "DesignCycleCount9C")
        minutes_to_full = minutes("AvgTimeToFull")
        minutes_to_empty = minutes("AvgTimeToEmpty")
        system_watts = watts(telemetry, "SystemLoad")
        usb_watts = (properties["PowerOutDetails"] as? [[String: Any]]).map { ports in
            ports.compactMap { watts($0, "Watts") }.reduce(0, +)
        }
        if plugged_in {
            charger_rating_watts = int(adapter, "Watts").map(Double.init)
            negotiated_watts = watts(distribution, "IPDInputPower")
            drawn_watts = watts(telemetry, "SystemPowerIn")
        }
    }

    static func current() -> BatteryReading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer {
            IOObjectRelease(service)
        }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
            let dict = props?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return BatteryReading(dict)
    }

    mutating func apply(_ live: LivePower, at date: Date = .now) {
        is_live = true
        updated = date
        milliamps = live.milliamps
        millivolts = live.millivolts
        current_mah = live.remaining_mah ?? current_mah
        celsius = live.celsius
        if plugged_in {
            drawn_watts = live.drawn_watts ?? drawn_watts
            system_watts = live.system_watts ?? system_watts
        } else if let watts = battery_watts, watts < 0 {
            system_watts = -watts
        }
    }

    var state: PowerState {
        guard let milliamps else { return .unknown }
        if plugged_in {
            if fully_charged {
                return .full
            }
            if abs(milliamps) < 50 {
                return .paused
            }
        }
        return milliamps > 0 ? .charging : .draining
    }

    var is_on_battery: Bool { state == .draining && !plugged_in }

    var battery_watts: Double? {
        guard let milliamps, let millivolts else { return nil }
        return Double(milliamps) * Double(millivolts) / 1_000_000
    }

    var mac_watts: Double? { system_watts.map { max(0, $0 - (usb_watts ?? 0)) } }

    var percent_per_hour: Double? {
        guard let milliamps, let capacity = max_mah, capacity > 0 else { return nil }
        return Double(milliamps) / Double(capacity) * 100
    }

    func minutes(to target: Int) -> Int? {
        guard state == .charging, let milliamps, let now = current_mah, let capacity = max_mah else {
            return nil
        }
        let needed = Double(target) / 100 * Double(capacity) - Double(now)
        return needed > 0 ? max(1, Int((needed / Double(milliamps) * 60).rounded())) : nil
    }

    // These follow the percentages macOS shows. The battery's own numbers are a little different.
    func capacityNow(health: Int?) -> Int? {
        guard let design = design_mah, design > 0, let health else { return nil }
        return Int((Double(design) * Double(health) / 100).rounded())
    }

    func chargeNow(health: Int?) -> Int? {
        guard let capacity = capacityNow(health: health), let percent else { return nil }
        return Int((Double(capacity) * Double(percent) / 100).rounded())
    }

    // macOS can keep charging a little as it reaches the limit.
    // Well past it, macOS is charging to full on purpose.
    func isFinishing(limit: Int?) -> Bool {
        guard state == .charging, let limit, let percent else { return false }
        return (limit...limit + 1).contains(percent)
    }

    func minutesUntilCharged(limit: Int?) -> Int? {
        guard state == .charging, !isFinishing(limit: limit) else { return nil }
        if let limit, (percent ?? 0) < limit {
            return minutes(to: limit)
        }
        return minutes_to_full
    }

    func finishTime(limit: Int?, from now: Date = .now) -> Date? {
        minutesUntilCharged(limit: limit).map { now.addingTimeInterval(Double($0) * 60) }
    }

    // Uses the percentage macOS shows, because that's what it compares with the limit.
    func minutesUntilDrained(limit: Int?) -> Int? {
        guard state == .draining, plugged_in, let limit, let percent, percent > limit,
            let rate = percent_per_hour, rate < 0
        else { return nil }
        return max(1, Int((Double(percent - limit) / -rate * 60).rounded()))
    }

    func emptyTime(from now: Date = .now) -> Date? {
        guard is_on_battery else { return nil }
        return minutes_to_empty.map { empty_at ?? now.addingTimeInterval(Double($0) * 60) }
    }

    func status(limit: Int?) -> String {
        switch state {
        case .full: return "Fully Charged"
        case .paused:
            if let limit, let percent, percent >= limit {
                return percent > limit + 1
                    ? "Not charging, above \(limit)% limit" : "Charged to \(limit)% Limit"
            }
            return "Not Charging"
        case .charging:
            if let limit, isFinishing(limit: limit) {
                return "Charged to \(limit)% Limit"
            }
            guard let minutes = minutesUntilCharged(limit: limit) else { return "Charging" }
            if let limit, (percent ?? 0) < limit {
                return "About \(formatMinutes(minutes)) until \(limit)% limit"
            }
            return "\(formatMinutes(minutes)) until full"
        case .draining:
            if plugged_in {
                if let limit, let percent, percent > limit {
                    let time =
                        minutesUntilDrained(limit: limit).map { " in \(formatMinutes($0))" } ?? " limit"
                    return "Draining to \(limit)%\(time)"
                }
                return "Plugged in, but using the battery"
            }
            return minutes_to_empty.map { "\(formatMinutes($0)) remaining" } ?? "Estimating time remaining…"
        case .unknown: return "No reading"
        }
    }
}

// Works out the time left from the power used over the last two minutes,
// so it reacts faster than macOS's own estimate.
struct LiveEstimate {
    static let window = 120.0
    static let needed = 20.0
    private var uses: [(date: Date, milliamps: Double, seconds: Double)] = []
    private var last: Date?
    private var shown: (minutes: Int, end: Date, date: Date)?
    private var has_restarted = false

    // After Low Power Mode changes or the charger comes out,
    // what was used before says little about what's next.
    mutating func restart() {
        uses = []
        last = nil
        shown = nil
        has_restarted = true
    }

    mutating func update(_ reading: inout BatteryReading, now: Date = .now) {
        guard reading.is_on_battery, let milliamps = reading.milliamps, let percent = reading.percent,
            let capacity = reading.max_mah
        else {
            if last != nil {
                restart()
            }
            return
        }
        if let last {
            let seconds = now.timeIntervalSince(last)
            // A long gap means the Mac was asleep.
            if seconds > 30 || seconds < 0 {
                restart()
            } else {
                uses.append((now, Double(-milliamps), seconds))
            }
        }
        last = now
        uses.removeAll { now.timeIntervalSince($0.date) > Self.window }
        let seconds = uses.reduce(0) { $0 + $1.seconds }
        guard seconds >= Self.needed else {
            // Just after opening, macOS's estimate is better than nothing.
            if has_restarted {
                reading.minutes_to_empty = nil
            }
            return
        }
        if shown.map({ now.timeIntervalSince($0.date) >= 15 }) ?? true {
            let average = uses.reduce(0) { $0 + $1.milliamps * $1.seconds } / seconds
            guard average > 0 else { return }
            let exact = Double(percent) / 100 * Double(capacity) / average * 60
            // Steps of 5 minutes keep it from flickering.
            let is_long = exact > 60
            shown = (
                is_long ? Int((exact / 5).rounded()) * 5 : max(1, Int(exact.rounded())),
                clock(now.addingTimeInterval(exact * 60), every: is_long ? 300 : 60), now
            )
        }
        reading.minutes_to_empty = shown?.minutes
        reading.empty_at = shown?.end
    }

    // Stays put until the new time is clearly different, so the clock doesn't creep back and forth.
    private func clock(_ end: Date, every step: Double) -> Date {
        if let old = shown?.end, abs(end.timeIntervalSince(old)) < step * 0.8 {
            return old
        }
        return Date(
            timeIntervalSinceReferenceDate: (end.timeIntervalSinceReferenceDate / step).rounded() * step
        )
    }
}

struct Sample: Identifiable, Equatable {
    let date: Date
    let watts: Double
    let segment: Int
    var id: Date { date }
}

struct History {
    static let keep: TimeInterval = 6 * 3600
    static let gap: TimeInterval = 120
    private(set) var samples: [Sample] = []

    mutating func add(_ reading: BatteryReading) {
        guard let date = reading.updated, let watts = reading.battery_watts else { return }
        if let last = samples.last, date <= last.date {
            return
        }
        var segment = 0
        if let last = samples.last {
            segment = last.segment + (date.timeIntervalSince(last.date) > Self.gap ? 1 : 0)
        }
        samples.append(Sample(date: date, watts: watts, segment: segment))
        if let first = samples.firstIndex(where: { date.timeIntervalSince($0.date) <= Self.keep }), first > 0
        {
            samples.removeFirst(first)
        }
    }

    func plotted(max_points: Int = 300) -> [Sample] {
        guard let first = samples.first, let last = samples.last, samples.count > max_points else {
            return samples
        }
        let width = (last.date.timeIntervalSince(first.date) / Double(max_points)).rounded(.up)
        var result: [Sample] = []
        var i = 0
        while i < samples.count {
            let start = samples[i]
            let bucket = (start.date.timeIntervalSince1970 / width).rounded(.down)
            var sum = 0.0
            var count = 0
            while i < samples.count, samples[i].segment == start.segment,
                (samples[i].date.timeIntervalSince1970 / width).rounded(.down) == bucket
            {
                sum += samples[i].watts
                count += 1
                i += 1
            }
            result.append(Sample(date: start.date, watts: sum / Double(count), segment: start.segment))
        }
        return result
    }
}

func formatWatts(_ watts: Double?, digits: Int = 1) -> String {
    watts.map { String(format: "%.\(digits)f W", $0) } ?? "–"
}

func formatMinutes(_ minutes: Int?) -> String {
    guard let minutes else { return "–" }
    let hours = minutes / 60
    let rest = minutes % 60
    if hours == 0 {
        return "\(rest) min"
    }
    return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
}

func formatTemperature(_ celsius: Double, unit: Bool = true) -> String {
    let fahrenheit = UnitTemperature(forLocale: .current) == .fahrenheit
    let degrees = Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())
    return unit ? "\(degrees) °\(fahrenheit ? "F" : "C")" : "\(degrees)°"
}

// Without AM or PM.
func formatShortClock(_ date: Date) -> String {
    date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
}

func formatClock(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

func formatCountdown(_ minutes: Int) -> String {
    String(format: "%d:%02d", minutes / 60, minutes % 60)
}

func formatClock(in minutes: Int) -> String {
    formatClock(.now.addingTimeInterval(Double(minutes) * 60))
}
