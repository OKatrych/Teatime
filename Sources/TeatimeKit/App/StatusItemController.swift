import AppKit
import Observation

/// The menu bar icon.
final class StatusItemController {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let controller: AwakeController
    private let preferences: Preferences
    private let panel: PanelController
    private var minuteTimer: DispatchSourceTimer?

    init(controller: AwakeController, preferences: Preferences, panel: PanelController) {
        self.controller = controller
        self.preferences = preferences
        self.panel = panel

        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        Task { [weak self] in
            for await _ in Observations({ (controller.session, preferences.showsTimeInMenuBar) }) { self?.render() }
        }
    }

    func openPanel() {
        guard let button = item.button else { return }
        controller.refresh()
        panel.open(under: button)
    }

    @objc private func clicked() {
        guard let button = item.button else { return }
        let isSecondary = NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        guard isSecondary != preferences.clickToggles else {
            controller.refresh()
            panel.toggle(under: button)
            return
        }
        controller.toggle()
        // A click that can't do its job needs an explanation.
        if controller.problem != nil { openPanel() }
    }

    private func render() {
        guard let button = item.button else { return }
        let session = controller.session
        button.image = MenuBarIcon(session).image

        minuteTimer?.cancel()
        minuteTimer = nil
        if preferences.showsTimeInMenuBar, let end = session?.endsAt {
            showTimeLeft(until: end, now: .now)
        } else {
            button.title = ""
        }

        let status = switch session?.brew {
        case nil: "Teatime: off"
        case .light: "Teatime: awake while the lid is open"
        case .strong: "Teatime: awake even with the lid closed"
        }
        button.toolTip = status
        button.setAccessibilityLabel(status)
    }

    private func showTimeLeft(until end: Date, now: Date) {
        item.button?.title = " " + Self.timeLeft(until: end, now: now)
        guard let next = Self.nextChange(until: end, now: now) else { return }
        // Wall-clock time, so the number is right again as soon as the Mac wakes up.
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + next.timeIntervalSinceNow)
        timer.setEventHandler { [weak self] in
            // If the timer is a moment early, the old number must not stay for another minute.
            MainActor.assumeIsolated { self?.showTimeLeft(until: end, now: max(.now, next)) }
        }
        timer.activate()
        minuteTimer = timer
    }

    nonisolated static func timeLeft(until end: Date, now: Date) -> String {
        let minutes = minutesLeft(until: end, now: now)
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// When timeLeft(until:now:) gets a new value. Nil in the last minute.
    nonisolated static func nextChange(until end: Date, now: Date) -> Date? {
        let minutes = minutesLeft(until: end, now: now)
        return minutes > 1 ? end.addingTimeInterval(TimeInterval(minutes - 1) * -60) : nil
    }

    /// Rounds up, so the last minute reads "1m" and not "0m".
    private nonisolated static func minutesLeft(until end: Date, now: Date) -> Int {
        max(Int((end.timeIntervalSince(now) / 60).rounded(.up)), 0)
    }
}
