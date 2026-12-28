import AppKit

final class SettingsPage: PageView {
    private let controller: AwakeController
    private let preferences: Preferences
    private let loginItem: any LoginItemControlling

    private lazy var opensAtLogin = SwitchRow("Open at login") { [weak self] in self?.setOpensAtLogin($0) }
    private lazy var startsOnLaunch = SwitchRow("Keep awake when Teatime opens") { [preferences] in preferences.startsOnLaunch = $0 }
    private lazy var startsWithExternalDisplay = SwitchRow("Keep awake with an external display") { [preferences, controller] in
        preferences.startsWithExternalDisplay = $0
        controller.externalDisplayPreferenceChanged()
    }
    private let batteryLimit = label("", .monospacedDigitSystemFont(ofSize: 13, weight: .regular), .secondaryLabelColor)
    private lazy var batterySlider = LimitSlider(preferences.batteryLimit, in: Preferences.batteryLimitRange) { [preferences, controller] limit, isDone in
        preferences.batteryLimit = limit
        if isDone { controller.limitsChanged() }
    }
    private lazy var stopsInLowPowerMode = SwitchRow("When Low Power Mode turns on") { [preferences] in preferences.stopsInLowPowerMode = $0 }
    private lazy var pausesOnUserSwitch = SwitchRow("Pause when switching users") { [preferences] in preferences.pausesOnUserSwitch = $0 }
    private lazy var letsDisplaySleep = SwitchRow("Let the display sleep") { [preferences, controller] in
        preferences.letsDisplaySleep = $0
        controller.displayPreferenceChanged()
    }
    private lazy var showsTimeInMenuBar = SwitchRow("Show time left in the menu bar") { [preferences] in preferences.showsTimeInMenuBar = $0 }
    private lazy var clickToggles = SwitchRow("Click the icon to start and stop") { [preferences] in preferences.clickToggles = $0 }
    private lazy var removeButton = NSButton(title: "Remove…", target: self, action: #selector(removePermission))
    private lazy var permission = Card(spacing: 0, insets: NSEdgeInsets(top: 7, left: 12, bottom: 7, right: 12), [
        Self.row([label("Strong mode is allowed"), removeButton]),
    ])

    init(controller: AwakeController, preferences: Preferences, loginItem: any LoginItemControlling, goBack: @escaping () -> Void) {
        self.controller = controller
        self.preferences = preferences
        self.loginItem = loginItem
        super.init()

        let back = PanelButton(.icon, "Back", symbol: "chevron.left", onClick: goBack)
        back.keyEquivalent = "["
        back.keyEquivalentModifierMask = .command
        addHeader("Settings", leading: back)

        let battery = stack(.vertical, spacing: 4, [Self.row([label("At low battery"), batteryLimit]), batterySlider])
        battery.edgeInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        batterySlider.widthAnchor.constraint(equalToConstant: Self.rowWidth).isActive = true

        addSection("Start", [opensAtLogin, startsOnLaunch, startsWithExternalDisplay])
        addSection("Stop", [battery, stopsInLowPowerMode, pausesOnUserSwitch])
        addSection("General", [letsDisplaySleep, showsTimeInMenuBar, clickToggles])
        addWide(permission)
        addWide(PanelButton(.primary, "Quit Teatime") { NSApp.terminate(nil) })

        showLoginItem()
        observe { [weak self] in self?.render() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        startsOnLaunch.show(preferences.startsOnLaunch)
        startsWithExternalDisplay.show(preferences.startsWithExternalDisplay, detail: "Automatic starts always use Light.")
        batteryLimit.stringValue = "\(preferences.batteryLimit)%"
        stopsInLowPowerMode.show(preferences.stopsInLowPowerMode)
        pausesOnUserSwitch.show(preferences.pausesOnUserSwitch)
        letsDisplaySleep.show(preferences.letsDisplaySleep)
        showsTimeInMenuBar.show(preferences.showsTimeInMenuBar)
        clickToggles.show(preferences.clickToggles,
                          detail: preferences.clickToggles ? "Right-click opens this panel." : "For now, right-click does this.")
        permission.isHidden = !controller.isPermissionInstalled
        removeButton.isEnabled = !controller.isAskingPermission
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
        opensAtLogin.show(loginItem.isEnabled,
                          detail: loginItem.needsApproval ? "Approve Teatime in System Settings > Login Items." : problem)
    }

    // MARK: Layout

    fileprivate static let rowWidth = contentWidth - 24

    fileprivate static func row(_ views: [NSView]) -> NSStackView {
        let row = stack(.horizontal, spacing: 8, views)
        row.distribution = .equalSpacing
        row.widthAnchor.constraint(equalToConstant: rowWidth).isActive = true
        return row
    }

    private func addSection(_ title: String, _ rows: [NSView]) {
        let title = label(title, .caption(.semibold), .secondaryLabelColor)
        title.spoken.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading"))
        let indented = stack(.horizontal, spacing: 0, [title])
        indented.edgeInsets.left = 12

        let lines = rows.dropFirst().flatMap { row in
            let line = NSBox()
            line.boxType = .separator
            line.widthAnchor.constraint(equalToConstant: Self.rowWidth).isActive = true
            return [line, row]
        }
        let card = Card(spacing: 0, insets: NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12), Array(rows.prefix(1)) + lines)
        let section = stack(.vertical, spacing: 5, [indented, card])
        section.alignment = .leading
        card.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true
        addWide(section)
    }
}

private final class SwitchRow: NSStackView {
    private let toggle = NSSwitch()
    private let detail = label("", .caption(), .secondaryLabelColor, width: 215)
    private let onChange: (Bool) -> Void
    private lazy var height = heightAnchor.constraint(greaterThanOrEqualToConstant: 34)

    init(_ title: String, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        let text = stack(.vertical, spacing: 1, [label(title), detail])
        text.alignment = .leading
        distribution = .equalSpacing
        for view in [text, toggle] { addArrangedSubview(view) }
        toggle.controlSize = .mini
        toggle.spoken.setAccessibilityLabel(title)
        toggle.target = self
        toggle.action = #selector(changed)
        height.isActive = true
        widthAnchor.constraint(equalToConstant: SettingsPage.rowWidth).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ isOn: Bool, detail text: String? = nil) {
        toggle.state = isOn ? .on : .off
        detail.stringValue = text ?? ""
        detail.isHidden = text == nil
        height.constant = text == nil ? 34 : 42
    }

    @objc private func changed() { onChange(toggle.state == .on) }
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
        spoken.setAccessibilityLabel("Battery limit")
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
