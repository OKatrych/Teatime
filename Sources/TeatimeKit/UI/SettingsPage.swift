import AppKit

final class SettingsPage: PageView {
    private let controller: AwakeController
    private let preferences: Preferences
    private let loginItem: any LoginItemControlling

    private lazy var opensAtLogin = SwitchRow("Open at login", width: Self.rowWidth) { [weak self] in self?.setOpensAtLogin($0) }
    private lazy var startsWithExternalDisplay = SwitchRow("Turn on when you connect a display",
                                                           "Teatime turns off when you disconnect the display.",
                                                           width: Self.rowWidth) { [preferences, controller] in
        preferences.startsWithExternalDisplay = $0
        controller.externalDisplayPreferenceChanged()
    }
    private let batteryLimit = label("", .monospacedDigitSystemFont(ofSize: 13, weight: .regular), .dim)
    private lazy var batterySlider = LimitSlider(preferences.batteryLimit, in: Preferences.batteryLimitRange) { [preferences, controller] limit, isDone in
        preferences.batteryLimit = limit
        if isDone { controller.limitsChanged() }
    }
    private lazy var removeButton = NSButton(title: "Remove…", target: self, action: #selector(removePermission))
    private lazy var permission = Self.separated(makePermissionRow())
    private lazy var showsTimeInMenuBar = SwitchRow("Show time left in the menu bar", width: Self.rowWidth) { [preferences] in
        preferences.showsTimeInMenuBar = $0
    }
    private lazy var clickToggles = SwitchRow("Click the icon to start and stop", "With this on, right-click opens the panel.",
                                              width: Self.rowWidth) { [preferences] in preferences.clickToggles = $0 }

    init(controller: AwakeController, preferences: Preferences, loginItem: any LoginItemControlling, goBack: @escaping () -> Void) {
        self.controller = controller
        self.preferences = preferences
        self.loginItem = loginItem
        super.init()

        let back = PanelButton(.icon, "Back", symbol: "chevron.left", onClick: goBack)
        back.keyEquivalent = "["
        back.keyEquivalentModifierMask = .command
        addHeader("Settings", leading: back)

        let battery = stack(.vertical, spacing: 4, [Self.row([label("Stop when the battery reaches"), batteryLimit]), batterySlider])
        battery.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 8, right: 0)
        batterySlider.widthAnchor.constraint(equalToConstant: Self.rowWidth).isActive = true

        addCard([opensAtLogin, Self.separated(startsWithExternalDisplay)])
        addCard([battery, permission])
        addCard([showsTimeInMenuBar, Self.separated(clickToggles)])

        showLoginItem()
        observe { [weak self] in self?.render() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        startsWithExternalDisplay.show(preferences.startsWithExternalDisplay)
        batteryLimit.stringValue = "\(preferences.batteryLimit)%"
        permission.isHidden = !controller.isPermissionInstalled
        removeButton.isEnabled = !controller.isAskingPermission
        showsTimeInMenuBar.show(preferences.showsTimeInMenuBar)
        clickToggles.show(preferences.clickToggles)
        onContentChange()
    }

    @objc private func removePermission() { Task { await controller.removePermission() } }

    private func setOpensAtLogin(_ isOn: Bool) {
        var problem: String?
        do { try loginItem.setEnabled(isOn) } catch { problem = error.localizedDescription }
        showLoginItem(problem: problem)
        onContentChange()
    }

    private func showLoginItem(problem: String? = nil) {
        opensAtLogin.show(loginItem.isEnabled)
        opensAtLogin.explain(loginItem.needsApproval ? "Approve Teatime in System Settings > Login Items." : problem ?? "")
    }

    // MARK: Layout

    private static let rowWidth = contentWidth - 24

    private static func row(_ views: [NSView]) -> NSStackView {
        let row = stack(.horizontal, spacing: 8, views)
        row.distribution = .equalSpacing
        row.widthAnchor.constraint(equalToConstant: rowWidth).isActive = true
        return row
    }

    private static func separated(_ row: NSView) -> NSView {
        stack(.vertical, spacing: 0, [separator(width: rowWidth), row])
    }

    private func makePermissionRow() -> NSView {
        let text = stack(.vertical, spacing: 1, [label("Lid permission"), label("Needed to stay awake with the lid closed.", .caption, .dim, width: 170)])
        text.alignment = .leading
        let row = Self.row([text, removeButton])
        row.heightAnchor.constraint(equalTo: text.heightAnchor, constant: 14).isActive = true
        return row
    }

    private func addCard(_ rows: [NSView]) {
        addWide(Card(spacing: 0, insets: NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12), rows))
    }
}

private final class LimitSlider: NSSlider {
    private let onChange: (_ limit: Int, _ isDone: Bool) -> Void
    private var isDragging = false

    init(_ value: Int, in range: ClosedRange<Int>, onChange: @escaping (Int, Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        minValue = Double(range.lowerBound)
        maxValue = Double(range.upperBound)
        integerValue = value
        controlSize = .small
        spoken.setAccessibilityLabel("Stop when the battery reaches")
        target = self
        action = #selector(changed)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Only the end of a drag counts as done, so passing over the current level doesn't stop anything.
    override func mouseDown(with event: NSEvent) {
        isDragging = true
        super.mouseDown(with: event)
        isDragging = false
        changed()
    }

    @objc private func changed() { onChange(Int(doubleValue.rounded()), !isDragging) }
}
