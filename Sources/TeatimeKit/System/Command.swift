import Foundation

/// Runs a system tool and waits for it.
nonisolated enum Command {
    struct Output: Sendable {
        var status: Int32
        var error: String
    }

    struct TimedOut: Error {}

    /// Blocks the caller, so only use it for tools that return in milliseconds.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 5) throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        // Fixed locale, so error text can be recognized.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe

        // Not waitUntilExit(): that spins the run loop and would let UI events in halfway.
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        guard done.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            throw TimedOut()
        }
        let error = (try? errorPipe.fileHandleForReading.readToEnd()) ?? Data()
        return Output(
            status: process.terminationStatus,
            error: String(decoding: error, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// For tools that wait on the user, such as the administrator prompt.
    @concurrent
    static func runInBackground(_ path: String, _ arguments: [String]) async throws -> Output {
        try run(path, arguments, timeout: 10 * 60)
    }
}
