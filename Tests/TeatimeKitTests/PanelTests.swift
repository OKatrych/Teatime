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
        // SwiftUI only describes its buttons when an assistive app asks for this.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")

        let preferences = preferences
        let controller = AwakeController(preferences: preferences, blocker: blocker, lid: lid, lidGuard: FakeGuard(),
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

    @Test func everyPageFitsThePanel() async throws {
        try await openPanel()
        try await expectFit()
        try await click("Settings")
        try await waitFor("Back")
        try await expectFit()
        try await click("Back")
        try await waitFor("Settings")
        try await expectFit()
    }

    @Test(arguments: [CGVector(dx: -11, dy: 0), CGVector(dx: 11, dy: 0), CGVector(dx: 0, dy: -11), CGVector(dx: 0, dy: 11)])
    func roundButtonsReactInTheWholeCircle(offset: CGVector) async throws {
        try await openPanel()
        try await click("Settings", offset: offset)
        try await waitFor("Back")
        try await click("Back", offset: offset)
        try await waitFor("Settings")
    }

    @Test func aPresetStartsASessionAndTheMainButtonEndsIt() async throws {
        try await openPanel()
        try await click("Keep awake for 15 minutes")
        try await expect { self.blocker.isRunning }
        #expect(preferences.minutes == 15)
        try await click("Let It Sleep")
        try await expect { self.controller.session == nil }
        #expect(!blocker.isRunning)
    }

    @Test func theCupStartsAndStopsAndOnlyMovesInBetween() async throws {
        try await openPanel()
        let tea = try #require(window?.contentView.flatMap(Self.tea))
        let center = tea.convert(CGPoint(x: tea.bounds.midX, y: tea.bounds.midY), to: nil)
        #expect(!tea.isMoving)
        try click(at: center)
        #expect(controller.session != nil)
        try await expect { tea.isMoving == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        try click(at: center)
        #expect(controller.session == nil)
        try await expect { !tea.isMoving }
    }

    @Test func strongAsksForPermissionAndThenStarts() async throws {
        lid.isPermissionInstalled = false
        try await openPanel()
        try await click("Strong, Even with the lid closed")
        try await expect { self.preferences.brew == .strong }
        try await click("Keep Awake for 1 hour")
        try await waitFor("Allow…")
        try await expectFit()
        #expect(controller.session == nil)
        try await click("Allow…")
        try await expect { self.controller.session?.brew == .strong }
        #expect(lid.isSleepDisabled)
        try await expectFit()
    }

    @Test func eachSwitchChangesItsOwnPreference() async throws {
        let switches: [(String, KeyPath<Preferences, Bool>)] = [
            ("Keep awake when Teatime opens", \.startsOnLaunch),
            ("Keep awake with an external display", \.startsWithExternalDisplay),
            ("When Low Power Mode turns on", \.stopsInLowPowerMode),
            ("Pause when switching users", \.pausesOnUserSwitch),
            ("Let the display sleep", \.letsDisplaySleep),
            ("Show time left in the menu bar", \.showsTimeInMenuBar),
            ("Click the icon to start and stop", \.clickToggles),
        ]
        try await openPanel()
        try await click("Settings")
        for (label, preference) in switches {
            let before = switches.map { preferences[keyPath: $0.1] }
            // Not a click, because a switch reads the event queue. See failOnEarlyExit.
            let toggle = try #require(try await waitFor(label) as? NSSwitch)
            toggle.state = toggle.state == .on ? .off : .on
            toggle.sendAction(toggle.action, to: toggle.target)
            try await expect { self.preferences[keyPath: preference] != before[switches.firstIndex { $0.0 == label }!] }
            #expect(zip(before, switches).filter { $0 != preferences[keyPath: $1.1] }.count == 1, "\(label)")
        }
    }
}

// MARK: - Driving the panel

private struct NotFound: Error, CustomStringConvertible {
    let description: String
}

extension PanelTests {
    private var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.contentView is NSGlassEffectView } }

    /// Not performClick(), which reads the event queue. See failOnEarlyExit.
    private func clickIcon() {
        guard let button = statusItem.item.button else { return }
        button.sendAction(button.action, to: button.target)
    }

    private func openPanel() async throws {
        clickIcon()
        try await waitFor("Settings")
    }

    /// Mouse events go straight to the window and not through the event queue. See failOnEarlyExit.
    private func click(_ label: String, offset: CGVector = .zero) async throws {
        let element = try await waitFor(label)
        let window = try #require(window)
        let frame = try #require(Self.frame(element))
        try click(at: window.convertPoint(fromScreen: CGPoint(x: frame.midX + offset.dx, y: frame.midY + offset.dy)))
    }

    private func click(at point: CGPoint) throws {
        let window = try #require(window)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    private static func tea(in view: NSView) -> TeaMotionView? {
        view as? TeaMotionView ?? view.subviews.lazy.compactMap(tea).first
    }

    /// The content is exactly as large as the window, so nothing is cut off.
    private func expectFit(_ location: SourceLocation = #_sourceLocation) async throws {
        try await Task.sleep(for: .milliseconds(400))  // Page changes are animated.
        let window = try #require(window)
        #expect(window.contentView?.frame == CGRect(origin: .zero, size: window.frame.size), sourceLocation: location)
    }

    private func expect(_ location: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        let deadline = Date.now + 3
        while !condition(), Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition(), sourceLocation: location)
    }

    /// Waits until the element is there and has stopped moving.
    @discardableResult
    private func waitFor(_ label: String) async throws -> NSObject {
        let deadline = Date.now + 3
        var lastFrame: CGRect?
        while Date.now < deadline {
            let element = elements().first { Self.label($0) == label }
            let frame = element.flatMap(Self.frame)
            if let element, frame == lastFrame { return element }
            lastFrame = frame
            try await Task.sleep(for: .milliseconds(50))
        }
        throw NotFound(description: "\"\(label)\" is not in the panel, only \(elements().compactMap(Self.label))")
    }

    /// Everything VoiceOver finds in the panel. SwiftUI's elements don't declare that they
    /// conform to NSAccessibilityProtocol, so they are read by key.
    private func elements() -> [NSObject] {
        func walk(_ element: NSObject) -> [NSObject] {
            [element] + (element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []).flatMap(walk)
        }
        return window?.contentView.map(walk) ?? []
    }

    /// The label of a switch is a separate text.
    private static func label(_ element: NSObject) -> String? {
        element.value(forKey: "accessibilityLabel") as? String
            ?? (element.value(forKey: "accessibilityTitleUIElement") as? NSObject)?.value(forKey: "accessibilityValue") as? String
    }

    private static func frame(_ element: NSObject) -> CGRect? { element.value(forKey: "accessibilityFrame") as? CGRect }
}
