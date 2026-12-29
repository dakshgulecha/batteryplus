import Foundation
import IOKit

struct LivePower {
    var milliamps: Int
    var millivolts: Int
    var remaining_mah: Int?
    var drawn_watts: Double?
    var system_watts: Double?
    var celsius: Double?
}

final class Sensors {
    private var connection: io_connect_t = 0
    private var info: [String: (size: UInt32, type: String)] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer {
            IOObjectRelease(service)
        }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit {
        IOServiceClose(connection)
    }

    func read() -> LivePower? {
        guard let milliamps = value("B0AC"), let millivolts = value("B0AV"), millivolts > 0 else {
            return nil
        }
        return LivePower(
            milliamps: Int(milliamps),
            millivolts: Int(millivolts),
            remaining_mah: value("B0RM").map { Int($0) },
            drawn_watts: value("PDTR"),
            system_watts: value("PSTR"),
            celsius: ["TB0T", "TB1T", "TB2T"].compactMap(value).filter { $0 > 0 && $0 < 100 }.max()
        )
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

    static func decode(_ bytes: [UInt8], type: String) -> Double? {
        switch (type, bytes.count) {
        case ("flt ", 4):
            let number = Double(Float(bitPattern: uint32(bytes, at: 0)))
            return number.isFinite ? number : nil
        case ("si16", 2): return Double(Int16(bitPattern: uint16(bytes)))
        case ("ui16", 2): return Double(uint16(bytes))
        default: return nil
        }
    }

    private static func uint16(_ bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[0]) | UInt16(bytes[1]) << 8
    }

    private static func uint32(_ bytes: [UInt8], at start: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[start + $1]) << (8 * UInt32($1)) }
    }

    private static func put(_ value: UInt32, into bytes: inout [UInt8], at start: Int) {
        for index in 0..<4 {
            bytes[start + index] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(index)))
        }
    }
}
