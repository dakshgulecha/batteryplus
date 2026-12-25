import Foundation
import IOKit

enum PowerState { case charging, draining, paused, full, unknown }

struct BatteryReading {
    var updated: Date?
    var isLive = false
    var percent: Int?
    var milliamps: Int?
    var millivolts: Int?
    var currentMAh: Int?
    var maxMAh: Int?
    var designMAh: Int?
    var pluggedIn = false
    var fullyCharged = false
    var minutesToFull: Int?
    var minutesToEmpty: Int?
    var chargerRatingWatts: Double?
    var negotiatedWatts: Double?
    var drawnWatts: Double?
    var systemWatts: Double?
    var usbWatts: Double?
    var cycles: Int?
    var ratedCycles: Int?
    var celsius: Double?

    init(_ p: [String: Any]) {
        // int64Value keeps the sign: a draining current is stored as a huge unsigned number.
        func int(_ d: [String: Any], _ key: String) -> Int? {
            (d[key] as? NSNumber).map { Int($0.int64Value) }
        }
        func minutes(_ key: String) -> Int? {
            int(p, key).flatMap { $0 > 0 && $0 < 65535 ? $0 : nil }
        }
        func watts(_ d: [String: Any], _ key: String) -> Double? {
            int(d, key).map { Double($0) / 1000 }
        }
        let battery = p["BatteryData"] as? [String: Any] ?? [:]
        let telemetry = p["PowerTelemetryData"] as? [String: Any] ?? [:]
        let distribution = p["PowerDistribution"] as? [String: Any] ?? [:]
        let adapter = p["AdapterDetails"] as? [String: Any] ?? [:]

        updated = int(p, "UpdateTime").map { Date(timeIntervalSince1970: Double($0)) }
        percent = int(p, "CurrentCapacity")
        milliamps = int(p, "InstantAmperage") ?? int(p, "Amperage")
        millivolts = int(p, "Voltage")
        currentMAh = int(p, "AppleRawCurrentCapacity") ?? int(battery, "AppleRawCurrentCapacity")
        maxMAh = int(p, "AppleRawMaxCapacity") ?? int(battery, "AppleRawMaxCapacity")
        designMAh = int(p, "DesignCapacity") ?? int(battery, "DesignCapacity")
        pluggedIn = (p["ExternalConnected"] as? NSNumber)?.boolValue ?? false
        fullyCharged = (p["FullyCharged"] as? NSNumber)?.boolValue ?? false
        cycles = int(p, "CycleCount")
        ratedCycles = int(p, "DesignCycleCount9C")
        minutesToFull = minutes("AvgTimeToFull")
        minutesToEmpty = minutes("AvgTimeToEmpty")
        systemWatts = watts(telemetry, "SystemLoad")
        usbWatts = (p["PowerOutDetails"] as? [[String: Any]]).map { ports in
            ports.compactMap { watts($0, "Watts") }.reduce(0, +)
        }
        if pluggedIn {
            chargerRatingWatts = int(adapter, "Watts").map(Double.init)
            negotiatedWatts = watts(distribution, "IPDInputPower")
            drawnWatts = watts(telemetry, "SystemPowerIn")
        }
    }

    static func current() -> BatteryReading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return BatteryReading(dict)
    }

    mutating func apply(_ live: LivePower, at date: Date = .now) {
        isLive = true
        updated = date
        milliamps = live.milliamps
        millivolts = live.millivolts
        currentMAh = live.remainingMAh ?? currentMAh
        celsius = live.celsius
        if pluggedIn {
            drawnWatts = live.drawnWatts ?? drawnWatts
            systemWatts = live.systemWatts ?? systemWatts
        } else if let watts = batteryWatts, watts < 0 {
            systemWatts = -watts
        }
    }

    var state: PowerState {
        guard let mA = milliamps else { return .unknown }
        if pluggedIn {
            if fullyCharged { return .full }
            if abs(mA) < 50 { return .paused }
        }
        return mA > 0 ? .charging : .draining
    }

    var batteryWatts: Double? {
        guard let mA = milliamps, let mV = millivolts else { return nil }
        return Double(mA) * Double(mV) / 1_000_000
    }

    var macWatts: Double? { systemWatts.map { max(0, $0 - (usbWatts ?? 0)) } }

    var percentPerHour: Double? {
        guard let mA = milliamps, let capacity = maxMAh, capacity > 0 else { return nil }
        return Double(mA) / Double(capacity) * 100
    }

    func minutes(to target: Int) -> Int? {
        guard state == .charging, let mA = milliamps, let now = currentMAh, let capacity = maxMAh else { return nil }
        let needed = Double(target) / 100 * Double(capacity) - Double(now)
        return needed > 0 ? max(1, Int((needed / Double(mA) * 60).rounded())) : nil
    }

    // These follow the percentages macOS shows. The battery's own numbers are a little different.
    func capacityNow(health: Int?) -> Int? {
        guard let design = designMAh, design > 0, let health else { return nil }
        return Int((Double(design) * Double(health) / 100).rounded())
    }

    func chargeNow(health: Int?) -> Int? {
        guard let capacity = capacityNow(health: health), let percent else { return nil }
        return Int((Double(capacity) * Double(percent) / 100).rounded())
    }

    var minutesTo80: Int? { minutes(to: 80) }

    // macOS can keep charging a little as it reaches the limit. Well past it, macOS is charging to full on purpose.
    func isFinishing(limit: Int?) -> Bool {
        guard state == .charging, let limit, let percent else { return false }
        return (limit...limit + 1).contains(percent)
    }

    func minutesUntilCharged(limit: Int?) -> Int? {
        guard state == .charging, !isFinishing(limit: limit) else { return nil }
        if let limit, (percent ?? 0) < limit { return minutes(to: limit) }
        return minutesToFull
    }

    func finishTime(limit: Int?, from now: Date = .now) -> Date? {
        minutesUntilCharged(limit: limit).map { now.addingTimeInterval(Double($0) * 60) }
    }

    // Uses the percentage macOS shows, because that's what it compares with the limit.
    func minutesUntilDrained(limit: Int?) -> Int? {
        guard state == .draining, pluggedIn, let limit, let percent, percent > limit,
              let rate = percentPerHour, rate < 0 else { return nil }
        return max(1, Int((Double(percent - limit) / -rate * 60).rounded()))
    }

    func emptyTime(from now: Date = .now) -> Date? {
        guard state == .draining, !pluggedIn else { return nil }
        return minutesToEmpty.map { now.addingTimeInterval(Double($0) * 60) }
    }

    func status(limit: Int?) -> String {
        switch state {
        case .full: return "Fully Charged"
        case .paused:
            if let limit, let percent, percent >= limit {
                return percent > limit + 1 ? "Not charging, above \(limit)% limit" : "Charged to \(limit)% Limit"
            }
            return "Not Charging"
        case .charging:
            if let limit, isFinishing(limit: limit) { return "Charged to \(limit)% Limit" }
            guard let minutes = minutesUntilCharged(limit: limit) else { return "Charging" }
            if let limit, (percent ?? 0) < limit { return "About \(formatMinutes(minutes)) until \(limit)% limit" }
            return "\(formatMinutes(minutes)) until full"
        case .draining:
            if pluggedIn {
                if let limit, let percent, percent > limit {
                    let time = minutesUntilDrained(limit: limit).map { " in \(formatMinutes($0))" } ?? " limit"
                    return "Draining to \(limit)%\(time)"
                }
                return "Plugged in, but using the battery"
            }
            return minutesToEmpty.map { "\(formatMinutes($0)) remaining" } ?? "Estimating time remaining…"
        case .unknown: return "No reading"
        }
    }
}

// Works out the time left from the power used over the last two minutes, so it reacts faster than macOS's own estimate.
struct LiveEstimate {
    static let window = 120.0, needed = 20.0
    private var uses: [(date: Date, milliamps: Double, seconds: Double)] = []
    private var last: Date?
    private var shown: (minutes: Int, date: Date)?
    private var hasRestarted = false

    // After Low Power Mode changes or the charger comes out, what was used before says little about what's next.
    mutating func restart() {
        uses = []
        last = nil
        shown = nil
        hasRestarted = true
    }

    mutating func update(_ r: inout BatteryReading, now: Date = .now) {
        guard r.state == .draining, !r.pluggedIn, let mA = r.milliamps, let percent = r.percent, let capacity = r.maxMAh else {
            if last != nil { restart() }
            return
        }
        if let last {
            let seconds = now.timeIntervalSince(last)
            // A long gap means the Mac was asleep.
            if seconds > 30 || seconds < 0 { restart() } else { uses.append((now, Double(-mA), seconds)) }
        }
        last = now
        uses.removeAll { now.timeIntervalSince($0.date) > Self.window }
        let seconds = uses.reduce(0) { $0 + $1.seconds }
        guard seconds >= Self.needed else {
            // Just after opening, macOS's estimate is better than nothing.
            if hasRestarted { r.minutesToEmpty = nil }
            return
        }
        if shown.map({ now.timeIntervalSince($0.date) >= 15 }) ?? true {
            let average = uses.reduce(0) { $0 + $1.milliamps * $1.seconds } / seconds
            guard average > 0 else { return }
            let exact = Double(percent) / 100 * Double(capacity) / average * 60
            // Steps of 5 minutes keep it from flickering.
            shown = (exact > 60 ? Int((exact / 5).rounded()) * 5 : max(1, Int(exact.rounded())), now)
        }
        r.minutesToEmpty = shown?.minutes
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

    mutating func add(_ r: BatteryReading) {
        guard let date = r.updated, let watts = r.batteryWatts else { return }
        if let last = samples.last, date <= last.date { return }
        var segment = 0
        if let last = samples.last {
            segment = last.segment + (date.timeIntervalSince(last.date) > Self.gap ? 1 : 0)
        }
        samples.append(Sample(date: date, watts: watts, segment: segment))
        if let first = samples.firstIndex(where: { date.timeIntervalSince($0.date) <= Self.keep }), first > 0 {
            samples.removeFirst(first)
        }
    }

    func plotted(maxPoints: Int = 300) -> [Sample] {
        guard let first = samples.first, let last = samples.last, samples.count > maxPoints else { return samples }
        let width = (last.date.timeIntervalSince(first.date) / Double(maxPoints)).rounded(.up)
        var result: [Sample] = []
        var i = 0
        while i < samples.count {
            let start = samples[i]
            let bucket = (start.date.timeIntervalSince1970 / width).rounded(.down)
            var sum = 0.0, n = 0
            while i < samples.count, samples[i].segment == start.segment,
                  (samples[i].date.timeIntervalSince1970 / width).rounded(.down) == bucket {
                sum += samples[i].watts; n += 1; i += 1
            }
            result.append(Sample(date: start.date, watts: sum / Double(n), segment: start.segment))
        }
        return result
    }
}

func formatWatts(_ w: Double?, digits: Int = 1) -> String {
    guard let w else { return "–" }
    return String(format: "%.\(digits)f W", w)
}

func formatMinutes(_ m: Int?) -> String {
    guard let m else { return "–" }
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}

func formatTemperature(_ celsius: Double, unit: Bool = true) -> String {
    let fahrenheit = UnitTemperature(forLocale: .current) == .fahrenheit
    let degrees = Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())
    return unit ? "\(degrees) °\(fahrenheit ? "F" : "C")" : "\(degrees)°"
}

func formatClock(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}
