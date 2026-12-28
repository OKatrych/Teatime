import Foundation
import Observation

/// Owns the one running session and everything that can start or end it.
@Observable
package final class AwakeController {
    package private(set) var session: Session?
    /// Why the last session ended, until the next one starts.
    package private(set) var lastStop: StopReason?
    package private(set) var problem: Problem?
    package private(set) var isAskingPermission = false
    package private(set) var isPermissionInstalled = false
    /// Lid sleep is off, but not because of this app.
    package private(set) var isSleepDisabledElsewhere = false
    package private(set) var power: PowerState

    @ObservationIgnored package var onAutomaticStop: (StopReason) -> Void = { _ in }

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let blocker: any SleepBlocking
    @ObservationIgnored private let lid: any LidSwitching
    @ObservationIgnored private let lidGuard: any LidGuarding
    @ObservationIgnored private let now: () -> Date

    @ObservationIgnored private var endTimer: DispatchSourceTimer?
    @ObservationIgnored private var holdsLid = false
    @ObservationIgnored private var areDisplaysHidden = false
    @ObservationIgnored private var hasExternalDisplay = false
    @ObservationIgnored private var pausedSession: Session?
    /// The strong session that is waiting for permission.
    @ObservationIgnored private var pendingSteep: Steep?

    package init(
        preferences: Preferences,
        blocker: any SleepBlocking,
        lid: any LidSwitching,
        lidGuard: any LidGuarding,
        power: PowerState,
        now: @escaping () -> Date = Date.init
    ) {
        self.preferences = preferences
        self.blocker = blocker
        self.lid = lid
        self.lidGuard = lidGuard
        self.power = power
        self.now = now
        blocker.onExit = { [weak self] in self?.blockerExited() }
        recoverFromCrash()
        refresh()
    }

    // MARK: - Starting

    @discardableResult
    package func start(_ steep: Steep, brew: Brew, origin: Session.Origin = .user) -> Bool {
        let start = now()
        let end = steep.end(from: start)
        if let end, end <= start { return false }
        let isBelowLimit = power.isAtOrBelow(preferences.batteryLimit)
        let started = begin(Session(brew: brew, startedAt: start, endsAt: end, origin: origin,
                                    ignoresBatteryLimit: isBelowLimit))
        pendingSteep = problem == .needsPermission ? steep : nil
        return started
    }

    /// Picks the mode for the next session and for a running one. Picking Strong asks for the
    /// permission right away if it is missing.
    package func select(_ brew: Brew) {
        preferences.brew = brew
        if brew == .light, problem == .needsPermission { dismissProblem() }
        if session != nil {
            switchBrew(to: brew)
        } else if brew == .strong, isPermissionMissing {
            problem = .needsPermission
        }
    }

    /// Changes the mode of a running session and keeps its end time.
    package func switchBrew(to brew: Brew) {
        guard var next = session, next.brew != brew else { return }
        next.brew = brew
        if !begin(next), problem == .needsPermission {
            pendingSteep = next.endsAt.map(Steep.until) ?? .indefinite
        }
    }

    package func toggle() {
        if session == nil {
            start(preferences.steep, brew: preferences.brew)
        } else {
            stop(.user)
        }
    }

    /// On failure, a session that is already running stays as it was.
    private func begin(_ next: Session) -> Bool {
        problem = nil
        if next.brew == .strong {
            if power.isAtOrBelow(preferences.batteryLimit) {
                problem = .batteryTooLow(limit: preferences.batteryLimit)
                return false
            }
            if power.isOverheating {
                problem = .tooHot
                return false
            }
        }
        do {
            if next.brew == .strong { try holdLid() }
            try blocker.start(keepsDisplayOn: keepsDisplayOn(for: next), until: next.endsAt)
        } catch {
            if session?.brew != .strong {
                releaseLid()
                if holdsLid { return false }  // releaseLid() has reported the worse problem.
            }
            problem = switch error {
            case LidSwitchError.needsPermission: .needsPermission
            case LidSwitchError.failed(let message): .failed(message)
            default: .failed(error.localizedDescription)
            }
            return false
        }
        if next.brew == .light { releaseLid() }
        session = next
        lastStop = nil
        scheduleEnd(at: next.endsAt)
        return true
    }

    /// In a closed Mac without another display, a lit screen only adds heat.
    private func keepsDisplayOn(for session: Session) -> Bool {
        !preferences.letsDisplaySleep && !(session.brew == .strong && areDisplaysHidden)
    }

    // MARK: - Stopping

    package func stop(_ reason: StopReason) {
        pendingSteep = nil
        guard session != nil else { return }
        session = nil
        problem = nil
        endTimer?.cancel()
        endTimer = nil
        blocker.stop()
        releaseLid()
        if reason.explanation != nil {
            lastStop = reason
            onAutomaticStop(reason)
        }
    }

    package func dismissProblem() {
        problem = nil
        pendingSteep = nil
    }

    private func scheduleEnd(at end: Date?) {
        endTimer?.cancel()
        endTimer = nil
        guard let end else { return }
        // Wall-clock time, so the deadline stays right if the Mac sleeps in between.
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + max(end.timeIntervalSince(now()), 0))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.endIfDue() }
        }
        timer.activate()
        endTimer = timer
    }

    package func endIfDue() {
        guard let end = session?.endsAt, end <= now().addingTimeInterval(0.5) else { return }
        stop(.timerEnded)
    }

    private func blockerExited() {
        guard let session else { return }
        // caffeinate has the same deadline and can finish just ahead of the timer.
        let isDue = session.endsAt.map { $0 <= now().addingTimeInterval(2) } ?? false
        stop(isDue ? .timerEnded : .interrupted)
    }

    // MARK: - Lid sleep

    private func holdLid() throws {
        guard !holdsLid else { return }
        // Arm the safety nets first, so there is no moment without them.
        preferences.ownsLidSleep = true
        do {
            try lidGuard.arm()
            try lid.setSleepDisabled(true)
            holdsLid = true
        } catch LidSwitchError.needsPermission {
            // sudo refused, so nothing changed.
            sleepWasRestored()
            throw LidSwitchError.needsPermission
        } catch {
            // The change may still have gone through. Undo it, and keep the safety nets until
            // that has worked.
            holdsLid = true
            releaseLid()
            throw error
        }
    }

    private func releaseLid() {
        guard holdsLid else { return }
        do {
            try lid.setSleepDisabled(false)
            sleepWasRestored()
        } catch {
            // The guard stays armed and tries again when Teatime quits.
            problem = .couldNotRestoreSleep
        }
    }

    private func sleepWasRestored() {
        holdsLid = false
        preferences.ownsLidSleep = false
        lidGuard.disarm()
        isSleepDisabledElsewhere = false
        if problem == .couldNotRestoreSleep { problem = nil }
    }

    private func recoverFromCrash() {
        guard preferences.ownsLidSleep else { return }
        if !lid.isSleepDisabled {
            preferences.ownsLidSleep = false
        } else if (try? lid.setSleepDisabled(false)) != nil {
            preferences.ownsLidSleep = false
        }
        // Otherwise refresh() reports it, and the panel offers to restore sleep.
    }

    /// Turns lid sleep back on, whoever turned it off. Asks for a password only if needed.
    package func restoreSleep() async {
        if (try? lid.setSleepDisabled(false)) != nil {
            sleepWasRestored()
            return
        }
        await askingPermission { () async throws(LidSwitchError) in
            if try await lid.restoreSleepAsAdministrator() { sleepWasRestored() }
        }
    }

    // MARK: - Permission

    /// Another app's sudoers rule can allow the same commands, so a missing file proves nothing.
    /// Turning lid sleep on when it is on already changes nothing and shows whether sudo agrees.
    private var isPermissionMissing: Bool {
        guard !lid.isPermissionInstalled, !lid.isSleepDisabled else { return false }
        do { try lid.setSleepDisabled(false) } catch { return error == .needsPermission }
        return false
    }

    /// Installs the permission, then starts the strong session that was waiting for it.
    package func allowStrong() async {
        await askingPermission { () async throws(LidSwitchError) in
            guard try await lid.installPermission() else { return }
            problem = nil
            guard let steep = pendingSteep else { return }
            if !start(steep, brew: .strong), problem == .needsPermission {
                problem = .failed("The permission is in place, but sudo still refuses. Your Mac may be managed by an organization that blocks this.")
            }
        }
    }

    package func removePermission() async {
        if session?.brew == .strong { stop(.user) }
        await askingPermission { () async throws(LidSwitchError) in _ = try await lid.removePermission() }
    }

    private func askingPermission(_ body: () async throws(LidSwitchError) -> Void) async {
        guard !isAskingPermission else { return }
        isAskingPermission = true
        do { try await body() }
        catch {
            if case .failed(let message) = error { problem = .failed(message) }
        }
        isAskingPermission = false
        refresh()
    }

    // MARK: - Reacting to the Mac

    /// Compares what Teatime believes with what the system says. Runs when the panel opens.
    package func refresh() {
        isPermissionInstalled = lid.isPermissionInstalled
        endIfDue()
        let isSleepDisabled = lid.isSleepDisabled
        if session?.brew == .strong, holdsLid, !isSleepDisabled { stop(.interrupted) }
        isSleepDisabledElsewhere = isSleepDisabled && !holdsLid
    }

    package func powerChanged(to new: PowerState) {
        let old = power
        power = new
        applySafetyPolicy(old: old)
    }

    /// Call after the user finishes changing a limit.
    package func limitsChanged() { applySafetyPolicy(old: power) }

    private func applySafetyPolicy(old: PowerState) {
        guard let current = session else { return }
        if let reason = SafetyPolicy.reasonToStop(
            current, was: old, now: power,
            batteryLimit: preferences.batteryLimit,
            stopsInLowPowerMode: preferences.stopsInLowPowerMode) {
            stop(reason)
        } else if current.ignoresBatteryLimit, !power.isAtOrBelow(preferences.batteryLimit) {
            // Charged past the limit, so from here on the limit counts again.
            session?.ignoresBatteryLimit = false
        }
    }

    /// Hidden means the lid is closed and there is no external display to look at.
    package func displaysChanged(areHidden: Bool) {
        guard areHidden != areDisplaysHidden else { return }
        areDisplaysHidden = areHidden
        displayPreferenceChanged()
    }

    /// Restarts caffeinate with the right display setting.
    package func displayPreferenceChanged() {
        guard let session else { return }
        do { try blocker.start(keepsDisplayOn: keepsDisplayOn(for: session), until: session.endsAt) }
        catch { problem = .failed(error.localizedDescription) }
    }

    /// Automatic starts are always light. Running with the lid closed should be a decision.
    package func startOnLaunch() {
        guard session == nil, !power.isAtOrBelow(preferences.batteryLimit) else { return }
        start(preferences.steep, brew: .light)
    }

    /// Only a real change counts, so a session the user stopped stays stopped.
    package func externalDisplayChanged(isConnected: Bool) {
        guard isConnected != hasExternalDisplay else { return }
        hasExternalDisplay = isConnected
        externalDisplayPreferenceChanged()
    }

    package func externalDisplayPreferenceChanged() {
        guard preferences.startsWithExternalDisplay else { return }
        if hasExternalDisplay, session == nil, !power.isAtOrBelow(preferences.batteryLimit) {
            start(.indefinite, brew: .light, origin: .externalDisplay)
        } else if !hasExternalDisplay, session?.origin == .externalDisplay {
            stop(.displayDisconnected)
        }
    }

    package func userSwitched(isActive: Bool) {
        if isActive {
            guard let paused = pausedSession else { return }
            pausedSession = nil
            if session == nil, paused.endsAt.map({ $0 > now() }) ?? true { _ = begin(paused) }
        } else if preferences.pausesOnUserSwitch, let session {
            stop(.userSwitched)
            pausedSession = session
        }
    }
}
