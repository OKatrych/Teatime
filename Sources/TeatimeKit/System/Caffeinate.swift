import Foundation

package protocol SleepBlocking: AnyObject {
    /// Called when the blocker stops without being asked to.
    var onExit: () -> Void { get set }
    /// Starts blocking idle sleep, or replaces the current settings without a gap.
    func start(keepsDisplayOn: Bool, until end: Date?) throws
    func stop()
}

/// Wraps `/usr/bin/caffeinate`.
package final class Caffeinate: SleepBlocking {
    package var onExit: () -> Void = {}
    private var process: Process?

    package init() {}

    package static func arguments(keepsDisplayOn: Bool, seconds: Int?, owner: Int32) -> [String] {
        var arguments = [keepsDisplayOn ? "-di" : "-i"]
        if let seconds { arguments += ["-t", String(max(seconds, 1))] }
        // Exit together with Teatime, even if Teatime crashes.
        return arguments + ["-w", String(owner)]
    }

    package func start(keepsDisplayOn: Bool, until end: Date?) throws {
        let next = Process()
        next.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        next.arguments = Self.arguments(
            keepsDisplayOn: keepsDisplayOn,
            seconds: end.map { Int($0.timeIntervalSinceNow.rounded(.up)) },
            owner: ProcessInfo.processInfo.processIdentifier)
        next.standardInput = FileHandle.nullDevice
        next.standardOutput = FileHandle.nullDevice
        next.standardError = FileHandle.nullDevice
        next.terminationHandler = { [weak self] ended in
            let pid = ended.processIdentifier
            Task { @MainActor in self?.processEnded(pid) }
        }
        try next.run()

        let previous = process
        process = next
        previous?.terminate()
    }

    package func stop() {
        let previous = process
        process = nil
        previous?.terminate()
    }

    private func processEnded(_ pid: Int32) {
        // A replaced or stopped process is no longer `process`, so its exit is ignored.
        guard process?.processIdentifier == pid else { return }
        process = nil
        onExit()
    }
}
