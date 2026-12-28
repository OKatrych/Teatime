import AppKit
import Observation

/// The menu bar icon.
final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let controller: AwakeController
    private let preferences: Preferences
    private let panel: PanelController
    private var minuteTimer: Timer?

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

        minuteTimer?.invalidate()
        minuteTimer = nil
        if preferences.showsTimeInMenuBar, let end = session?.endsAt {
            button.title = " " + Self.timeLeft(until: end, now: .now)
            let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.item.button?.title = " " + Self.timeLeft(until: end, now: .now)
                }
            }
            timer.tolerance = 3
            RunLoop.main.add(timer, forMode: .common)
            minuteTimer = timer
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

    /// Rounds up, so the last minute reads "1m" and not "0m".
    nonisolated static func timeLeft(until end: Date, now: Date) -> String {
        let minutes = max(Int((end.timeIntervalSince(now) / 60).rounded(.up)), 0)
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
