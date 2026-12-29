import AppKit

enum Quit {
    static func target(for app: AppEnergy) -> NSRunningApplication? {
        app.pids.lazy.compactMap { NSRunningApplication(processIdentifier: $0) }.first { running in
            guard running.activationPolicy != .prohibited, running.processIdentifier != getpid(),
                let path = running.bundleURL?.path
            else { return false }
            return isQuittable(path: path)
        }
    }

    static func isQuittable(path: String) -> Bool {
        path.hasSuffix(".app") && !path.hasPrefix("/System/Library/")
            && path.components(separatedBy: ".app/").count == 1
    }
}
