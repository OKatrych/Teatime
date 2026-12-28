import Foundation

/// The three things Teatime does as administrator.
///
/// Each runs in a second copy of the Teatime binary, because AppleScript needs the main thread and
/// would freeze the app while the prompt is open. `osascript` would work too, but macOS then warns
/// about an unverified script instead of naming Teatime.
///
/// The copy takes only the name of a task, never a script. Otherwise any program could get its own
/// script approved under Teatime's name.
package enum AdministratorTask: String, CaseIterable {
    case installPermission, removePermission, restoreSleep

    package static let argument = "--administrator-task"
    private static let cancelled: Int32 = 2

    private var script: String {
        switch self {
        case .installPermission: LidSwitch.installScript(uid: getuid())
        case .removePermission: "/bin/rm -f \(LidSwitch.rulePath)"
        case .restoreSleep: "/usr/bin/pmset -a disablesleep 0"
        }
    }

    /// macOS 27 shows its own text instead.
    private var prompt: String {
        switch self {
        case .installPermission: "Teatime wants permission to keep your Mac awake with the lid closed."
        case .removePermission: "Teatime wants to remove its lid-closed permission."
        case .restoreSleep: "Teatime wants to let your Mac sleep normally again."
        }
    }

    var source: String {
        "do shell script \(Self.literal(script)) with prompt \(Self.literal(prompt)) with administrator privileges"
    }

    static func literal(_ text: String) -> String {
        "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    /// Returns false if the user cancels.
    func run() async throws(LidSwitchError) -> Bool {
        let output: Command.Output
        do {
            guard let binary = Bundle.main.executablePath else { throw CocoaError(.fileNoSuchFile) }
            output = try await Command.runInBackground(binary, [Self.argument, rawValue])
        } catch { throw .failed("The administrator prompt didn't open.") }

        switch output.status {
        case 0: return true
        case Self.cancelled: return false
        default: throw .failed(output.error)
        }
    }

    /// The second copy itself.
    package static func runAndExit() -> Never {
        guard let task = CommandLine.arguments.last.flatMap({ AdministratorTask(rawValue: $0) }) else { exit(1) }
        var error: NSDictionary?
        if NSAppleScript(source: task.source)?.executeAndReturnError(&error) != nil, error == nil { exit(0) }
        if error?[NSAppleScript.errorNumber] as? Int == -128 { exit(cancelled) }  // The user pressed Cancel.
        let message = error?[NSAppleScript.errorMessage] as? String ?? "The administrator prompt didn't open."
        FileHandle.standardError.write(Data(message.utf8))
        exit(1)
    }
}
