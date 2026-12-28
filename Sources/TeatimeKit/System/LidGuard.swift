import Foundation

package protocol LidGuarding: AnyObject {
    func arm() throws
    func disarm()
}

/// Restores lid sleep if Teatime crashes or is force quit during a strong session.
///
/// `pmset disablesleep` outlives the process that set it. Without this, a crash would leave a
/// closed Mac running in a bag. The guard is a second copy of the Teatime binary that waits on a
/// pipe. The system closes the pipe when Teatime dies for any reason, and that wakes the guard.
package final class LidGuard: LidGuarding {
    package static let argument = "--lid-guard"

    private var process: Process?
    private var pipe: Pipe?

    package init() {}

    package func arm() throws {
        guard process?.isRunning != true else { return }
        let guardProcess = Process()
        guardProcess.executableURL = Bundle.main.executableURL
        guardProcess.arguments = [Self.argument]
        let pipe = Pipe()
        guardProcess.standardInput = pipe
        // If the guard is ever gone, disarm() must get an error instead of a fatal SIGPIPE.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try guardProcess.run()
        process = guardProcess
        self.pipe = pipe
    }

    package func disarm() {
        // A byte before the end of the stream means "all clear".
        try? pipe?.fileHandleForWriting.write(contentsOf: Data([1]))
        try? pipe?.fileHandleForWriting.close()
        pipe = nil
        process = nil
    }

    /// The guard process itself.
    package static func runAndExit() -> Never {
        // Outlive a `killall Teatime`, which signals the guard too.
        for name in [SIGTERM, SIGINT, SIGHUP] { signal(name, SIG_IGN) }
        let message = try? FileHandle.standardInput.read(upToCount: 1)
        if message?.isEmpty == false { exit(0) }

        for _ in 0..<5 {
            let output = try? Command.run("/usr/bin/sudo", LidSwitch.pmsetArguments(disabled: false))
            if output?.status == 0 { exit(0) }
            sleep(1)
        }
        exit(1)
    }
}
