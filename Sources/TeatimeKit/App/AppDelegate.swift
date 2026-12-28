import AppKit

package final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private let powerMonitor = PowerMonitor()
    private let notifier = Notifier()
    private lazy var controller = AwakeController(
        preferences: preferences, blocker: Caffeinate(), lid: LidSwitch(), lidGuard: LidGuard(),
        power: PowerMonitor.currentPower())
    private lazy var panel = PanelController(
        content: { [unowned self] in PanelView(controller: controller, preferences: preferences, loginItem: LoginItem()) },
        shouldStayOpen: { [unowned self] in controller.isAskingPermission })
    private lazy var statusItem = StatusItemController(controller: controller, preferences: preferences, panel: panel)
    private var areDisplaysHidden = false

    package func applicationDidFinishLaunching(_ notification: Notification) {
        _ = statusItem
        controller.onAutomaticStop = { [notifier] in notifier.sessionEnded($0) }
        Task { [controller, notifier] in
            for await isAwake in Observations({ controller.session != nil }) where isAwake { notifier.requestPermissionOnce() }
        }

        powerMonitor.onPowerChange = { [controller] in controller.powerChanged(to: $0) }
        powerMonitor.onLidChange = { [weak self] _ in self?.displaysChanged() }
        powerMonitor.start()

        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.displaysChanged() }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.controller.userSwitched(isActive: false) }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.controller.userSwitched(isActive: true) }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.controller.refresh() }

        if preferences.startsOnLaunch { controller.startOnLaunch() }
        displaysChanged()
        if preferences.isFirstLaunch() || controller.isSleepDisabledElsewhere {
            // Give the menu bar a moment to place the icon.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [statusItem] in statusItem.openPanel() }
        }
    }

    package func applicationWillTerminate(_ notification: Notification) { controller.stop(.quit) }

    /// Opening the app again shows the panel, which helps if the notch hides the icon.
    package func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem.openPanel()
        return false
    }

    package func application(_ application: NSApplication, open urls: [URL]) {
        for command in urls.compactMap(URLCommand.init) {
            switch command {
            case .activate(let steep, let brew):
                controller.start(steep ?? preferences.steep, brew: brew ?? preferences.brew)
            case .deactivate: controller.stop(.user)
            case .toggle: controller.toggle()
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (AppDelegate) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }

    private func displaysChanged() {
        let hasExternalDisplay = NSScreen.screens.contains { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return id.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        }
        controller.externalDisplayChanged(isConnected: hasExternalDisplay)

        let areHidden = PowerMonitor.isLidClosed == true && !hasExternalDisplay
        controller.displaysChanged(areHidden: areHidden)
        if areHidden, !areDisplaysHidden, controller.session?.brew == .strong {
            // Closing the lid no longer sleeps the Mac, so turn the screen off here. This also
            // locks the Mac, if it is set to lock when the display turns off.
            _ = try? Command.run("/usr/bin/pmset", ["displaysleepnow"])
        }
        areDisplaysHidden = areHidden
    }
}
