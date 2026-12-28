import Foundation
import TeatimeKit

package final class FakeBlocker: SleepBlocking {
    package var onExit: () -> Void = {}
    package var error: (any Error)?
    package private(set) var isRunning = false
    package private(set) var keepsDisplayOn = false
    package private(set) var end: Date?

    package init() {}

    package func start(keepsDisplayOn: Bool, until end: Date?) throws {
        if let error { throw error }
        isRunning = true
        self.keepsDisplayOn = keepsDisplayOn
        self.end = end
    }

    package func stop() { isRunning = false }

    package func exitUnexpectedly() {
        isRunning = false
        onExit()
    }
}

package final class FakeLid: LidSwitching {
    package var isSleepDisabled = false
    package var isPermissionInstalled: Bool
    /// Another app's sudoers rule covers the same commands.
    package var isAllowedByAnotherApp = false
    package var userAcceptsPrompt = true
    /// Makes every change fail, even with permission.
    package var isBroken = false
    /// Reports a failure when sleep is turned off, although the change goes through.
    package var failsLate = false

    package init(isPermissionInstalled: Bool = true) { self.isPermissionInstalled = isPermissionInstalled }

    package func setSleepDisabled(_ disabled: Bool) throws(LidSwitchError) {
        if isBroken { throw .failed("broken") }
        guard isPermissionInstalled || isAllowedByAnotherApp else { throw .needsPermission }
        isSleepDisabled = disabled
        if disabled, failsLate { throw .failed("late") }
    }

    package func installPermission() async throws(LidSwitchError) -> Bool {
        if userAcceptsPrompt { isPermissionInstalled = true }
        return userAcceptsPrompt
    }

    package func removePermission() async throws(LidSwitchError) -> Bool {
        if userAcceptsPrompt { isPermissionInstalled = false }
        return userAcceptsPrompt
    }

    package func restoreSleepAsAdministrator() async throws(LidSwitchError) -> Bool {
        if userAcceptsPrompt { isSleepDisabled = false }
        return userAcceptsPrompt
    }
}

package final class FakeGuard: LidGuarding {
    package private(set) var isArmed = false
    package init() {}
    package func arm() throws { isArmed = true }
    package func disarm() { isArmed = false }
}

package struct FakeLoginItem: LoginItemControlling {
    package init() {}
    package var isEnabled: Bool { true }
    package var needsApproval: Bool { false }
    package func setEnabled(_ enabled: Bool) throws {}
}
