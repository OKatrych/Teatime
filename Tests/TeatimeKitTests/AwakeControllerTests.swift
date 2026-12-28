import Foundation
import TeatimeFakes
import Testing
@testable import TeatimeKit

@Suite struct AwakeControllerTests {
    let defaults: UserDefaults
    let preferences: Preferences
    let blocker = FakeBlocker()
    let lid = FakeLid()
    let lidGuard = FakeGuard()
    let clock = Clock()

    final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    init() {
        let name = "teatime-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        preferences = Preferences(defaults)
    }

    func makeController(power: PowerState = PowerState(batteryLevel: 80)) -> AwakeController {
        AwakeController(preferences: preferences, blocker: blocker, lid: lid, lidGuard: lidGuard,
                        power: power, now: { [clock] in clock.now })
    }

    // MARK: Light

    @Test func lightOnlyUsesCaffeinate() {
        let controller = makeController()
        controller.start(.minutes(30), brew: .light)
        #expect(blocker.isRunning)
        #expect(blocker.keepsDisplayOn)
        #expect(blocker.end == clock.now.addingTimeInterval(1800))
        #expect(!lid.isSleepDisabled)
        controller.stop(.user)
        #expect(!blocker.isRunning)
        #expect(controller.lastStop == nil)
    }

    @Test func timerEndsTheSessionAndReportsIt() {
        let controller = makeController()
        var reported: [StopReason] = []
        controller.onAutomaticStop = { reported.append($0) }
        controller.start(.minutes(5), brew: .light)
        clock.now += 299
        controller.endIfDue()
        #expect(controller.session != nil)
        clock.now += 1
        controller.endIfDue()
        #expect(controller.session == nil)
        #expect(reported == [.timerEnded])
    }

    @Test func realTimerFires() async throws {
        let controller = AwakeController(preferences: preferences, blocker: blocker, lid: lid,
                                         lidGuard: lidGuard, power: PowerState())
        controller.start(.seconds(1), brew: .light)
        try await Task.sleep(for: .seconds(1.5))
        #expect(controller.lastStop == .timerEnded)
    }

    @Test func caffeinateDyingEndsTheSession() {
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        blocker.exitUnexpectedly()
        #expect(controller.lastStop == .interrupted)
        #expect(!lid.isSleepDisabled)
    }

    @Test func extendingMovesTheEndAndRefillsTheCup() {
        let controller = makeController()
        controller.start(.minutes(60), brew: .light)
        clock.now += 1800
        controller.extend(byMinutes: 30)
        let end = clock.now.addingTimeInterval(3600)
        #expect(controller.session?.endsAt == end && blocker.end == end)
        #expect(controller.session?.fractionLeft(at: clock.now) == 2.0 / 3)
    }

    @Test func extendingNeedsAnEndToMove() {
        let controller = makeController()
        controller.extend(byMinutes: 30)
        #expect(controller.session == nil)
        controller.start(.indefinite, brew: .light)
        controller.extend(byMinutes: 30)
        #expect(controller.session?.endsAt == nil)
    }

    @Test func aFailedExtensionKeepsTheOldEnd() {
        let controller = makeController()
        controller.start(.minutes(60), brew: .strong)
        let end = controller.session?.endsAt
        blocker.error = CocoaError(.fileNoSuchFile)
        controller.extend(byMinutes: 30)
        #expect(controller.session?.endsAt == end)
        #expect(lid.isSleepDisabled && lidGuard.isArmed)
    }

    @Test func pastEndTimeIsRejected() {
        let controller = makeController()
        #expect(!controller.start(.until(clock.now), brew: .light))
        #expect(controller.session == nil)
    }

    // MARK: Strong

    @Test func strongHoldsTheLidWithSafetyNets() {
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        #expect(lid.isSleepDisabled && lidGuard.isArmed && preferences.ownsLidSleep)
        controller.stop(.quit)
        #expect(!lid.isSleepDisabled && !lidGuard.isArmed && !preferences.ownsLidSleep)
    }

    @Test func switchingModeKeepsTheDeadline() {
        let controller = makeController()
        controller.start(.minutes(60), brew: .light)
        let end = controller.session?.endsAt
        controller.switchBrew(to: .strong)
        #expect(lid.isSleepDisabled)
        controller.switchBrew(to: .light)
        #expect(!lid.isSleepDisabled && !lidGuard.isArmed)
        #expect(controller.session?.endsAt == end)
    }

    @Test func missingPermissionLeavesEverythingAsItWas() {
        lid.isPermissionInstalled = false
        let controller = makeController()
        controller.start(.minutes(60), brew: .light)
        controller.switchBrew(to: .strong)
        #expect(controller.problem == .needsPermission)
        #expect(controller.session?.brew == .light)
        #expect(blocker.isRunning && !lidGuard.isArmed && !preferences.ownsLidSleep)
    }

    @Test func allowingStartsTheWaitingSession() async {
        lid.isPermissionInstalled = false
        let controller = makeController()
        controller.start(.minutes(60), brew: .strong)
        #expect(controller.session == nil)
        await controller.allowStrong()
        #expect(controller.session?.brew == .strong)
        #expect(controller.session?.endsAt == clock.now.addingTimeInterval(3600))
        #expect(controller.problem == nil)
    }

    @Test func cancellingThePromptKeepsAsking() async {
        lid.isPermissionInstalled = false
        lid.userAcceptsPrompt = false
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        await controller.allowStrong()
        #expect(controller.session == nil)
        #expect(controller.problem == .needsPermission)
        #expect(!controller.isAskingPermission)
    }

    @Test func pickingStrongAsksWithoutStarting() async {
        lid.isPermissionInstalled = false
        let controller = makeController()
        controller.select(.strong)
        #expect(controller.problem == .needsPermission)
        controller.select(.light)
        #expect(controller.problem == nil)
        controller.select(.strong)
        await controller.allowStrong()
        #expect(controller.problem == nil && controller.session == nil && !lid.isSleepDisabled)
        #expect(lid.isPermissionInstalled && preferences.brew == .strong)
    }

    @Test func removingThePermissionTurnsStrongOff() async {
        preferences.brew = .strong
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        await controller.removePermission()
        #expect(controller.session == nil && !lid.isSleepDisabled)
        #expect(preferences.brew == .light)
    }

    @Test func pickingStrongAgainKeepsTheWaitingSession() async {
        lid.isPermissionInstalled = false
        let controller = makeController()
        controller.start(.minutes(60), brew: .strong)
        controller.select(.strong)
        await controller.allowStrong()
        #expect(controller.session?.brew == .strong)
    }

    @Test func pickingStrongDoesNotAskWhenAnotherAppsRuleAllowsIt() {
        lid.isPermissionInstalled = false
        lid.isAllowedByAnotherApp = true
        let controller = makeController()
        controller.select(.strong)
        #expect(controller.problem == nil)
    }

    @Test func pickingStrongLeavesAnotherAppsSettingAlone() {
        lid.isPermissionInstalled = false
        lid.isAllowedByAnotherApp = true
        lid.isSleepDisabled = true
        makeController().select(.strong)
        #expect(lid.isSleepDisabled)
    }

    @Test func failureToRestoreSleepIsNeverHidden() async {
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        lid.isBroken = true
        controller.stop(.user)
        #expect(controller.problem == .couldNotRestoreSleep)
        #expect(lidGuard.isArmed && preferences.ownsLidSleep)
        await controller.restoreSleep()
        #expect(!lid.isSleepDisabled && !lidGuard.isArmed && !preferences.ownsLidSleep)
        #expect(controller.problem == nil)
    }

    @Test func failedStartThatWentThroughAnywayIsUndone() {
        lid.failsLate = true
        let controller = makeController()
        controller.start(.indefinite, brew: .light)
        controller.switchBrew(to: .strong)
        #expect(!lid.isSleepDisabled && !lidGuard.isArmed && !preferences.ownsLidSleep)
        #expect(controller.problem == .failed("late"))
        #expect(controller.session?.brew == .light)
    }

    @Test func safetyNetsStayWhenTheUndoFailsToo() {
        lid.isBroken = true
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        #expect(controller.session == nil)
        #expect(lidGuard.isArmed && preferences.ownsLidSleep)
        #expect(controller.problem == .couldNotRestoreSleep)
    }

    @Test func caffeinateFailureReleasesTheLid() {
        blocker.error = CocoaError(.fileNoSuchFile)
        let controller = makeController()
        #expect(!controller.start(.indefinite, brew: .strong))
        #expect(!lid.isSleepDisabled && !lidGuard.isArmed)
    }

    @Test func leftoverFromACrashIsCleanedUp() {
        preferences.ownsLidSleep = true
        lid.isSleepDisabled = true
        let controller = makeController()
        #expect(!lid.isSleepDisabled && !preferences.ownsLidSleep)
        #expect(!controller.isSleepDisabledElsewhere)
    }

    @Test func anotherAppsSettingIsReportedNotChanged() {
        lid.isSleepDisabled = true
        let controller = makeController()
        #expect(controller.isSleepDisabledElsewhere)
        #expect(lid.isSleepDisabled)
    }

    @Test func strongEndsWhenSomethingElseTurnsSleepBackOn() {
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        lid.isSleepDisabled = false
        controller.refresh()
        #expect(controller.lastStop == .interrupted)
    }

    @Test func hiddenDisplaysMaySleepOnlyInStrong() {
        let controller = makeController()
        controller.start(.indefinite, brew: .strong)
        controller.displaysChanged(areHidden: true)
        #expect(!blocker.keepsDisplayOn)
        controller.displaysChanged(areHidden: false)
        #expect(blocker.keepsDisplayOn)
        controller.start(.indefinite, brew: .light)
        controller.displaysChanged(areHidden: true)
        #expect(blocker.keepsDisplayOn)
    }

    // MARK: Safety

    @Test func strongStopsAtTheBatteryLimit() {
        let controller = makeController(power: PowerState(onBattery: true, batteryLevel: 21))
        controller.start(.indefinite, brew: .strong)
        controller.powerChanged(to: PowerState(onBattery: true, batteryLevel: 20))
        #expect(controller.lastStop == .lowBattery(20))
        #expect(!lid.isSleepDisabled)
        #expect(!controller.start(.indefinite, brew: .strong))
        #expect(controller.problem == .batteryTooLow(limit: 20))
    }

    @Test func lightStartedBelowTheLimitKeepsRunningUntilRecharged() {
        let controller = makeController(power: PowerState(onBattery: true, batteryLevel: 10))
        controller.start(.indefinite, brew: .light)
        controller.powerChanged(to: PowerState(onBattery: true, batteryLevel: 9))
        #expect(controller.session != nil)
        controller.powerChanged(to: PowerState(onBattery: false, batteryLevel: 60))
        controller.powerChanged(to: PowerState(onBattery: true, batteryLevel: 20))
        #expect(controller.lastStop == .lowBattery(20))
    }

    @Test func pluggedInIgnoresTheLimit() {
        let controller = makeController(power: PowerState(onBattery: false, batteryLevel: 5))
        #expect(controller.start(.indefinite, brew: .strong))
        controller.powerChanged(to: PowerState(onBattery: false, batteryLevel: 4))
        #expect(controller.session != nil)
    }

    @Test func lowPowerModeStopsOnlyWhenItTurnsOn() {
        let saving = PowerState(onBattery: true, batteryLevel: 80, lowPowerMode: true)
        let controller = makeController(power: saving)
        controller.start(.indefinite, brew: .light)
        controller.powerChanged(to: PowerState(onBattery: true, batteryLevel: 79, lowPowerMode: true))
        #expect(controller.session != nil)
        controller.powerChanged(to: PowerState(onBattery: true, batteryLevel: 79))
        controller.powerChanged(to: saving)
        #expect(controller.lastStop == .lowPowerMode)
    }

    @Test func heatStopsOnlyStrong() {
        let controller = makeController()
        controller.start(.indefinite, brew: .light)
        controller.powerChanged(to: PowerState(isOverheating: true))
        #expect(controller.session != nil)
        controller.powerChanged(to: PowerState())
        controller.switchBrew(to: .strong)
        controller.powerChanged(to: PowerState(isOverheating: true))
        #expect(controller.lastStop == .overheating)
    }

    // MARK: Automatic starts

    @Test func automaticStartsAreAlwaysLight() {
        preferences.brew = .strong
        preferences.startsWithExternalDisplay = true
        let controller = makeController()
        controller.externalDisplayChanged(isConnected: true)
        #expect(controller.session?.brew == .light)
        controller.externalDisplayChanged(isConnected: false)
        #expect(controller.lastStop == .displayDisconnected)
    }

    @Test func disconnectingADisplayKeepsAManualSession() {
        preferences.startsWithExternalDisplay = true
        let controller = makeController()
        controller.start(.indefinite, brew: .light)
        controller.externalDisplayChanged(isConnected: true)
        controller.externalDisplayChanged(isConnected: false)
        #expect(controller.session != nil)
    }

    @Test func aStoppedDisplaySessionStaysStopped() {
        preferences.startsWithExternalDisplay = true
        let controller = makeController()
        controller.externalDisplayChanged(isConnected: true)
        controller.stop(.user)
        controller.externalDisplayChanged(isConnected: true)  // For example, a resolution change.
        #expect(controller.session == nil)
    }
}
