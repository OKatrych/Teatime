import AppKit
import TeatimeFakes
import Testing

@testable import TeatimeKit

/// Clicks through the real menu bar icon and panel. Only the parts that would change the Mac
/// are fakes. The panel is visible on screen while this runs.
@Suite(.serialized) final class PanelTests {
    let preferences = Preferences(UserDefaults(suiteName: "teatime-tests-\(UUID().uuidString)")!)
    let blocker = FakeBlocker()
    let lid = FakeLid()
    let controller: AwakeController
    let panel: PanelController
    let statusItem: StatusItemController

    private nonisolated(unsafe) static var running = 0  // A count, because deinit can run after the next init.
    /// AppKit stops the run loop if a test makes it read the event queue. The process then ends
    /// with status 0, which looks like a success.
    private static let failOnEarlyExit: Void = {
        atexit {
            guard PanelTests.running > 0 else { return }
            fputs("error: the test process ended in the middle of a panel test\n", stderr)
            _exit(1)
        }
    }()

    init() async throws {
        Self.failOnEarlyExit
        Self.running += 1
        NSApplication.shared.setActivationPolicy(.accessory)

        let preferences = preferences
        let controller = AwakeController(
            preferences: preferences, blocker: blocker, lid: lid, lidGuard: FakeGuard(),
            power: PowerState(batteryLevel: 80))
        self.controller = controller
        panel = PanelController(
            content: { PanelView(controller: controller, preferences: preferences, loginItem: FakeLoginItem()) },
            shouldStayOpen: { true })
        statusItem = StatusItemController(controller: controller, preferences: preferences, panel: panel)
        // The icon starts below the screen, until the menu bar has placed it.
        try await expect { (self.statusItem.item.button?.window?.frame.minY ?? 0) > 0 }
    }

    isolated deinit {
        Self.running -= 1
        panel.close()
        NSStatusBar.system.removeStatusItem(statusItem.item)
    }

    // MARK: Tests

    @Test func theIconOpensAndClosesThePanel() async throws {
        try await openPanel()
        clickIcon()
        try await expect { self.window == nil }
        #expect(controller.session == nil)
    }

    @Test func theIconStartsAndStopsWhenThatIsPreferred() {
        preferences.clickToggles = true
        clickIcon()
        #expect(controller.session != nil)
        clickIcon()
        #expect(controller.session == nil)
        #expect(window == nil)
    }

    @Test func theIconChangesItsTimeOnTheMinute() async throws {
        preferences.showsTimeInMenuBar = true
        controller.start(.seconds(61.5), brew: .light)
        let end = try #require(controller.session?.endsAt)
        try await expect { self.statusItem.item.button?.title == " 2m" }
        try await expect { self.statusItem.item.button?.title == " 1m" }
        #expect(abs(end.timeIntervalSinceNow - 60) < 0.3)
    }

    @Test(arguments: [59.9, 60, 60.1, 119.7, 3600, 3661.3, 17_999.99])
    func theNextChangeIsWhenTheTextChanges(secondsLeft: TimeInterval) {
        let now = Date.now
        let end = now.addingTimeInterval(secondsLeft)
        let text = StatusItemController.timeLeft(until: end, now: now)
        guard let next = StatusItemController.nextChange(until: end, now: now) else {
            #expect(text == "1m")
            return
        }
        #expect(next > now)
        #expect(StatusItemController.timeLeft(until: end, now: next.addingTimeInterval(-0.01)) == text)
        #expect(StatusItemController.timeLeft(until: end, now: next) != text)
    }

    @Test func everyStateFitsThePanel() async throws {
        try await openPanel()
        try await expectFit()
        try await openSettings()
        try await expectFit()
        try await click("Back")
        try await waitFor("Settings and Quit")
        for steep in [Steep.minutes(60), .indefinite] {
            controller.start(steep, brew: .light)
            try await waitFor("Let It Sleep")
            try await expectFit()
        }
        lid.isBroken = true
        controller.start(.indefinite, brew: .strong)
        try await waitFor("Try Again")
        try await expectFit()
    }

    @Test(arguments: [CGVector(dx: -13, dy: 0), CGVector(dx: 13, dy: 0), CGVector(dx: 0, dy: -13), CGVector(dx: 0, dy: 13)])
    func roundButtonsReactInTheWholeCircle(offset: CGVector) async throws {
        try await openPanel()
        // Not a click, because an open menu reads the event queue. See failOnEarlyExit.
        _ = try await pointToClick("Settings and Quit", offset: offset)
        try await openSettings()
        try await click("Back", offset: offset)
        try await waitFor("Settings and Quit")
    }

    @Test func aTimeStartsASessionThatCanBeExtendedAndEnded() async throws {
        try await openPanel()
        try await click("Keep awake for 15 minutes")
        try await expect { self.blocker.isRunning }
        #expect(preferences.minutes == 15)
        let end = try #require(controller.session?.endsAt)
        try await click("Add 30 minutes")
        #expect(controller.session?.endsAt == end.addingTimeInterval(1800))
        try await click("Let It Sleep")
        #expect(controller.session == nil)
        #expect(!blocker.isRunning)
    }

    @Test func aDoubleClickDoesNotStopWhatItStarted() async throws {
        try await openPanel()
        let start = try await pointToClick("Keep awake until the set time")
        try click(at: start)
        try await expect { self.elements().contains { Self.label($0) == "Let It Sleep" } }
        try click(at: start)
        #expect(controller.session != nil)
        // The two buttons really are in the same place.
        try await expect { (self.window?.contentView?.hitTest(start) as? NSButton)?.title == "Let It Sleep" }
    }

    @Test func theCupOnlyMovesWhileASessionRuns() async throws {
        try await openPanel()
        let tea = try #require(window?.contentView.flatMap { Self.find(TeacupView.self, in: $0) })
        #expect(!tea.isMoving)
        try await click("Keep awake until you stop it")
        try await expect { tea.isMoving == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        try await click("Let It Sleep")
        try await expect { !tea.isMoving }
    }

    @Test func theLidSwitchAsksForPermission() async throws {
        lid.isPermissionInstalled = false
        try await openPanel()
        try await flip("Also with the lid closed")
        try await waitFor("Allow…")
        try await expectFit()
        try await click("Not Now")
        try await waitFor("Also with the lid closed")
        #expect(preferences.brew == .light)
        try await flip("Also with the lid closed")
        try await click("Allow…")
        try await expect { self.lid.isPermissionInstalled }
        #expect(controller.session == nil && preferences.brew == .strong)
        try await click("Keep awake for 1 hour")
        #expect(controller.session?.brew == .strong)
        #expect(lid.isSleepDisabled)
    }

    @Test func anotherAppsSettingCanBeIgnoredOrUndone() async throws {
        lid.isSleepDisabled = true
        try await openPanel()
        try await click("Not Now")
        try await waitFor("Keep awake for 1 hour")
        #expect(lid.isSleepDisabled)
        panel.close()
        try await Task.sleep(for: .milliseconds(250))  // See PanelController.toggle.
        try await openPanel()
        try await click("Turn Sleep On")
        try await waitFor("Keep awake for 1 hour")
        #expect(!lid.isSleepDisabled)
    }

    @Test func theKeyboardWorks() async throws {
        try await openPanel()
        try press("\r", code: 36)
        try await expect { self.controller.session != nil }
        // The highlighted time, and not the one in the time field.
        #expect(abs(try #require(controller.session?.endsAt).timeIntervalSinceNow - 3600) < 2)
        try await openSettings()
        try press("[", code: 33, .command)
        try await waitFor("Let It Sleep")
        try press("\r", code: 36)
        try await expect { self.controller.session == nil }
        try press("\u{1b}", code: 53)
        try await expect { self.window == nil }
    }

    @Test func returnInTheTimeFieldStartsUntilThatTime() async throws {
        try await openPanel()
        let field = try #require(window?.contentView.flatMap { Self.find(NSDatePicker.self, in: $0) })
        #expect(try #require(window).makeFirstResponder(field))
        try press("\r", code: 36)
        #expect(controller.session?.endsAt == field.dateValue)
    }

    @Test func eachSwitchChangesItsOwnPreference() async throws {
        let switches: [(String, KeyPath<Preferences, Bool>)] = [
            ("Let the screen turn off", \.letsDisplaySleep),
            ("Turn on when you connect a display", \.startsWithExternalDisplay),
            ("Show time left in the menu bar", \.showsTimeInMenuBar),
            ("Click the icon to start and stop", \.clickToggles),
        ]
        try await openPanel()
        for (index, (label, _)) in switches.enumerated() {
            if index == 1 { try await openSettings() }
            let before = switches.map { preferences[keyPath: $0.1] }
            try await flip(label)
            let changed = switches.indices.filter { preferences[keyPath: switches[$0].1] != before[$0] }
            #expect(changed == [index], "\(label)")
        }
    }
}

// MARK: - Driving the panel

private struct NotFound: Error, CustomStringConvertible {
    let description: String
}

extension PanelTests {
    private var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.contentView is NSVisualEffectView } }

    /// Not performClick(), which reads the event queue. See failOnEarlyExit.
    private func clickIcon() {
        guard let button = statusItem.item.button else { return }
        button.sendAction(button.action, to: button.target)
    }

    private func openPanel() async throws {
        clickIcon()
        try await waitFor("Settings and Quit")
    }

    private func openSettings() async throws {
        try press(",", code: 43, .command)
        try await waitFor("Back")
    }

    /// Not a click, because a switch reads the event queue. See failOnEarlyExit.
    private func flip(_ label: String) async throws {
        let toggle = try #require(try await waitFor(label) as? NSSwitch)
        toggle.state = toggle.state == .on ? .off : .on
        toggle.sendAction(toggle.action, to: toggle.target)
    }

    /// Mouse events go straight to the window and not through the event queue. See failOnEarlyExit.
    private func click(_ label: String, offset: CGVector = .zero) async throws {
        try click(at: try await pointToClick(label, offset: offset))
    }

    /// Waits until the button takes clicks. It doesn't right after the panel has changed.
    private func pointToClick(_ label: String, offset: CGVector = .zero) async throws -> CGPoint {
        let button = try await waitFor(label)
        let window = try #require(window)
        // Looked up each time, because the button's place in the window changes while the window grows.
        var point: CGPoint {
            let frame = button.accessibilityFrame()
            return window.convertPoint(fromScreen: CGPoint(x: frame.midX + offset.dx, y: frame.midY + offset.dy))
        }
        var hit: NSView? { window.contentView?.hitTest(point) }
        try await expect("\(label): \(point) in \(window.frame) hits \(String(describing: hit))") { hit is PanelButton }
        return point
    }

    private func click(at point: CGPoint) throws {
        let window = try #require(window)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        view as? T ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    private static func controls(in view: NSView) -> [NSView] {
        if view.isHidden { return [] }
        return view is PanelButton || view is NSSwitch || view is NSDatePicker ? [view] : view.subviews.flatMap(controls)
    }

    private func press(_ key: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
        let window = try #require(window)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: code))
        if modifiers.isEmpty { window.sendEvent(event) } else { #expect(window.performKeyEquivalent(with: event)) }
    }

    /// The content is exactly as large as the window, so nothing is cut off, and no control covers another.
    private func expectFit(_ location: SourceLocation = #_sourceLocation) async throws {
        try await Task.sleep(for: .milliseconds(400))  // Page changes are animated.
        let window = try #require(window)
        let page = try #require(window.contentView.flatMap { Self.find(PageView.self, in: $0) })
        #expect(page.frame.size == window.frame.size, sourceLocation: location)
        #expect(page.fittingSize.height == window.frame.height, sourceLocation: location)
        let frames = Self.controls(in: page).map { $0.convert($0.bounds, to: page) }
        for (index, frame) in frames.enumerated() {
            #expect(page.bounds.contains(frame), sourceLocation: location)
            #expect(!frames[..<index].contains { $0.intersects(frame) }, sourceLocation: location)
        }
    }

    private func expect(
        _ details: @autoclosure () -> String = "", _ location: SourceLocation = #_sourceLocation, _ condition: () -> Bool
    ) async throws {
        let deadline = Date.now + 3
        while !condition(), Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition(), "\(details())", sourceLocation: location)
    }

    /// Waits until the element is there and has stopped moving.
    @discardableResult
    private func waitFor(_ label: String) async throws -> any NSAccessibilityProtocol {
        let deadline = Date.now + 3
        var lastFrame: CGRect?
        while Date.now < deadline {
            let element = elements().first { Self.label($0) == label }
            let frame = element?.accessibilityFrame()
            if let element, frame == lastFrame { return element }
            lastFrame = frame
            try await Task.sleep(for: .milliseconds(50))
        }
        throw NotFound(description: "\"\(label)\" is not in the panel, only \(elements().compactMap(Self.label))")
    }

    /// Everything VoiceOver finds in the panel.
    private func elements() -> [any NSAccessibilityProtocol] {
        func walk(_ element: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
            [element] + (element.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }.flatMap(walk)
        }
        return window?.contentView.map(walk) ?? []
    }

    private static func label(_ element: any NSAccessibilityProtocol) -> String? {
        [element.accessibilityLabel(), element.accessibilityTitle()].compactMap(\.self).first { !$0.isEmpty }
    }
}
