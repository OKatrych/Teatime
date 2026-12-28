import Foundation
import IOKit

package enum LidSwitchError: Error, Equatable {
    case needsPermission
    case failed(String)
}

package protocol LidSwitching: AnyObject {
    /// The live kernel flag, whoever set it.
    var isSleepDisabled: Bool { get }
    var isPermissionInstalled: Bool { get }
    func setSleepDisabled(_ disabled: Bool) throws(LidSwitchError)
    /// These show the system's administrator prompt. They return false if the user cancels.
    func installPermission() async throws(LidSwitchError) -> Bool
    func removePermission() async throws(LidSwitchError) -> Bool
    func restoreSleepAsAdministrator() async throws(LidSwitchError) -> Bool
}

/// Turns all sleep off or on with `pmset disablesleep`, including sleep on lid close.
///
/// The flag needs root. A sudoers rule limited to two exact commands lets Teatime flip it
/// without a password each time.
package final class LidSwitch: LidSwitching {
    nonisolated static let rulePath = "/etc/sudoers.d/teatime"

    package init() {}

    package var isSleepDisabled: Bool { PowerRoot.flag("SleepDisabled") ?? false }
    package var isPermissionInstalled: Bool { FileManager.default.fileExists(atPath: Self.rulePath) }

    nonisolated static func pmsetArguments(disabled: Bool) -> [String] {
        ["-n", "/usr/bin/pmset", "-a", "disablesleep", disabled ? "1" : "0"]
    }

    package func setSleepDisabled(_ disabled: Bool) throws(LidSwitchError) {
        let output: Command.Output
        do { output = try Command.run("/usr/bin/sudo", Self.pmsetArguments(disabled: disabled)) }
        catch { throw .failed("pmset didn't respond.") }

        guard output.status == 0 else {
            // sudo's own complaints start with "sudo:". Anything else came from pmset.
            throw output.error.hasPrefix("sudo:") ? .needsPermission : .failed(output.error)
        }
        // Trust only the kernel's answer. It can follow a few milliseconds after pmset exits.
        let deadline = Date.now.addingTimeInterval(1.5)
        while isSleepDisabled != disabled {
            guard Date.now < deadline else { throw .failed("macOS didn't accept the sleep setting.") }
            usleep(2000)
        }
    }

    /// The rule names the user by number, so no user name ends up in a root shell.
    package nonisolated static func rule(uid: uid_t) -> String {
        "#\(uid) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
    }

    /// Writes to a temporary name first. sudo skips files with a dot in the name, so a broken
    /// rule can never go live.
    package nonisolated static func installScript(uid: uid_t) -> String {
        """
        set -e; umask 077; /bin/mkdir -p /etc/sudoers.d; \
        tmp=$(/usr/bin/mktemp /etc/sudoers.d/.teatime.XXXXXX); \
        trap '/bin/rm -f \"$tmp\"' EXIT; \
        /usr/bin/printf '%s\\n' '\(rule(uid: uid))' > \"$tmp\"; \
        /usr/sbin/visudo -cqf \"$tmp\"; \
        /usr/sbin/chown root:wheel \"$tmp\"; \
        /bin/chmod 0440 \"$tmp\"; \
        /bin/mv -f \"$tmp\" \(rulePath)
        """
    }

    package func installPermission() async throws(LidSwitchError) -> Bool {
        try await runAsAdministrator(
            Self.installScript(uid: getuid()),
            prompt: "Teatime wants permission to keep your Mac awake with the lid closed.")
    }

    package func removePermission() async throws(LidSwitchError) -> Bool {
        try await runAsAdministrator(
            "/bin/rm -f \(Self.rulePath)",
            prompt: "Teatime wants to remove its lid-closed permission.")
    }

    package func restoreSleepAsAdministrator() async throws(LidSwitchError) -> Bool {
        try await runAsAdministrator(
            "/usr/bin/pmset -a disablesleep 0",
            prompt: "Teatime wants to let your Mac sleep normally again.")
    }

    private func runAsAdministrator(_ script: String, prompt: String) async throws(LidSwitchError) -> Bool {
        // The text travels as arguments, so it needs no AppleScript escaping.
        let source = """
            on run argv
            do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges
            end run
            """
        let output: Command.Output
        do { output = try await Command.runInBackground("/usr/bin/osascript", ["-e", source, script, prompt]) }
        catch { throw .failed("The administrator prompt didn't open.") }

        if output.status == 0 { return true }
        if output.error.contains("(-128)") { return false }  // The user pressed Cancel.
        throw .failed(output.error)
    }
}

/// Reads flags from the kernel's power management root.
nonisolated enum PowerRoot {
    static func flag(_ name: String) -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, name as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }
}
