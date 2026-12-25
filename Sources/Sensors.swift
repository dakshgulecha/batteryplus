import Foundation
import IOKit

struct LivePower {
    var milliamps: Int
    var millivolts: Int
    var remainingMAh: Int?
    var drawnWatts: Double?
    var systemWatts: Double?
    var celsius: Double?
}

final class Sensors {
    private var connection: io_connect_t = 0
    private var info: [String: (size: UInt32, type: String)] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit { IOServiceClose(connection) }

    func read() -> LivePower? {
        guard let mA = value("B0AC"), let mV = value("B0AV"), mV > 0 else { return nil }
        return LivePower(milliamps: Int(mA), millivolts: Int(mV), remainingMAh: value("B0RM").map { Int($0) },
                         drawnWatts: value("PDTR"), systemWatts: value("PSTR"),
                         celsius: ["TB0T", "TB1T", "TB2T"].compactMap(value).filter { $0 > 0 && $0 < 100 }.max())
    }

    // The driver takes and returns an 80-byte message. Offsets: key 0, size 28, type 32,
    // result 40, command 42, data 48. Command 9 describes a key and command 5 reads it.
    private func value(_ key: String) -> Double? {
        var message = [UInt8](repeating: 0, count: 80)
        Self.put(key.utf8.reduce(0) { $0 << 8 | UInt32($1) }, into: &message, at: 0)
        if info[key] == nil {
            message[42] = 9
            guard let reply = send(message) else { return nil }
            let type = String(decoding: reply[32..<36].reversed(), as: UTF8.self)
            info[key] = (Self.uint32(reply, at: 28), type)
        }
        guard let (size, type) = info[key], size <= 32 else { return nil }
        Self.put(size, into: &message, at: 28)
        message[42] = 5
        guard let reply = send(message) else { return nil }
        return Self.decode(Array(reply[48..<(48 + Int(size))]), type: type)
    }

    private func send(_ message: [UInt8]) -> [UInt8]? {
        var reply = [UInt8](repeating: 0, count: 80)
        var size = reply.count
        let status = IOConnectCallStructMethod(connection, 2, message, message.count, &reply, &size)
        return status == KERN_SUCCESS && reply[40] == 0 ? reply : nil
    }

    static func decode(_ b: [UInt8], type: String) -> Double? {
        switch (type, b.count) {
        case ("flt ", 4):
            let v = Double(Float(bitPattern: uint32(b, at: 0)))
            return v.isFinite ? v : nil
        case ("si16", 2): return Double(Int16(bitPattern: UInt16(b[0]) | UInt16(b[1]) << 8))
        case ("ui16", 2): return Double(UInt16(b[0]) | UInt16(b[1]) << 8)
        default: return nil
        }
    }

    private static func uint32(_ b: [UInt8], at i: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(b[i + $1]) << (8 * UInt32($1)) }
    }

    private static func put(_ v: UInt32, into b: inout [UInt8], at i: Int) {
        for n in 0..<4 { b[i + n] = UInt8(truncatingIfNeeded: v >> (8 * UInt32(n))) }
    }
}
