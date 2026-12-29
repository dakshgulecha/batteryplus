import Foundation

// Runs a command-line tool and waits for it.
enum Tool {
    struct Result {
        var output: Data
        var pid: Int32
        var succeeded: Bool
    }

    static func run(_ path: String, _ arguments: [String]) -> Result? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }

        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(
            output: output,
            pid: process.processIdentifier,
            succeeded: process.terminationStatus == 0
        )
    }
}
