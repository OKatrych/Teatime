import AppKit
import Observation

/// The content of the panel. It shows one page at a time and is as high as that page needs.
package final class PanelView: NSView {
    package enum Page { case main, settings }

    package static let width: CGFloat = 320

    /// Called inside an animation, so the window can change its height along with the content.
    var onHeightChange: (CGFloat) -> Void = { _ in }

    private let controller: AwakeController
    private let preferences: Preferences
    private let loginItem: any LoginItemControlling
    private var page: PageView

    package init(controller: AwakeController, preferences: Preferences,
                 loginItem: any LoginItemControlling, page: Page = .main) {
        self.controller = controller
        self.preferences = preferences
        self.loginItem = loginItem
        self.page = PageView()
        super.init(frame: .zero)
        self.page = add(page)
        setFrameSize(NSSize(width: Self.width, height: self.page.fittingSize.height))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The page hangs from the top while the window changes its height.
    package override var isFlipped: Bool { true }

    private func add(_ page: Page) -> PageView {
        let view: PageView = switch page {
        case .main: MainPage(controller: controller, preferences: preferences) { [weak self] in self?.show(.settings) }
        case .settings: SettingsPage(controller: controller, preferences: preferences, loginItem: loginItem) { [weak self] in self?.show(.main) }
        }
        view.onContentChange = { [weak self] in self?.contentChanged() }
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
        return view
    }

    private func show(_ page: Page) {
        let previous = self.page
        self.page = add(page)
        self.page.alphaValue = 0
        layoutSubtreeIfNeeded()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            previous.animator().alphaValue = 0
            self.page.animator().alphaValue = 1
            onHeightChange(self.page.fittingSize.height)
        } completionHandler: {
            MainActor.assumeIsolated { previous.removeFromSuperview() }
        }
    }

    private func contentChanged() {
        guard window != nil else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.allowsImplicitAnimation = true
            layoutSubtreeIfNeeded()
            onHeightChange(page.fittingSize.height)
        }
    }
}

/// A column with a title.
class PageView: NSStackView {
    static let contentWidth = PanelView.width - 32

    var onContentChange: () -> Void = {}

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        spacing = 14
        edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        widthAnchor.constraint(equalToConstant: PanelView.width).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func addHeader(_ title: String, leading: NSView? = nil, trailing: NSView? = nil) {
        let header = NSView()
        let title = label(title, .body(.bold))
        for view in [title, leading, trailing].compactMap(\.self) {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
            view.centerYAnchor.constraint(equalTo: header.centerYAnchor).isActive = true
        }
        title.centerXAnchor.constraint(equalTo: header.centerXAnchor).isActive = true
        leading?.leadingAnchor.constraint(equalTo: header.leadingAnchor).isActive = true
        trailing?.trailingAnchor.constraint(equalTo: header.trailingAnchor).isActive = true
        header.heightAnchor.constraint(equalToConstant: 28).isActive = true
        addWide(header)
    }

    func addWide(_ view: NSView) {
        addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true
    }

    /// Runs `update` now, and again whenever something it has read changes.
    func observe(_ update: @escaping @MainActor () -> Void) {
        withObservationTracking(update) { [weak self] in
            Task { @MainActor in self?.observe(update) }
        }
    }
}

private final class MainPage: PageView {
    private let controller: AwakeController
    private let preferences: Preferences

    private let cup = TeacupView(isAnimated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    private let time = label("", timeFont)
    private let detail = label("", .callout(), .secondaryLabelColor, width: contentWidth)
    private var notice: NSView?
    private var noticeState: (Problem?, Bool, Bool) = (nil, false, false)
    private var tiles: [ModeTile] = []
    private var chips: [(minutes: Int, button: PanelButton)] = []
    private let endTime = NSDatePicker()
    private lazy var endTimeStart = PanelButton(.chip, "Start", isSelected: true) { [weak self] in self?.startUntilEndTime() }
    private lazy var endTimeCard = makeEndTimeCard()
    private lazy var endTimeButton = PanelButton(.plain, "Choose an end time…") { [weak self] in self?.chooseEndTime() }
    private lazy var mainButton = PanelButton(.primary) { [controller] in controller.toggle() }
    private let batteryText = label("", .caption(), .secondaryLabelColor)
    private let batterySymbol = symbol("powerplug", .caption(), .secondaryLabelColor)
    private var secondTimer: Timer?

    private static let presets = [15, 30, 60, 120, 300, 0]
    private static let timeFont: NSFont = {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 34) } ?? font
    }()

    private var brew: Brew { controller.session?.brew ?? preferences.brew }

    init(controller: AwakeController, preferences: Preferences, openSettings: @escaping () -> Void) {
        self.controller = controller
        self.preferences = preferences
        super.init()

        addHeader("Teatime", trailing: PanelButton(.icon, "Settings", symbol: "gearshape", onClick: openSettings))

        cup.onClick = { [controller] in controller.toggle() }
        detail.alignment = .center
        let status = stack(.vertical, spacing: 2, [cup, time, detail])
        status.setCustomSpacing(6, after: cup)
        addWide(status)

        tiles = Brew.allCases.map { brew in
            ModeTile(brew) { [controller, preferences] in
                preferences.brew = brew
                if controller.session != nil { controller.switchBrew(to: brew) }
            }
        }
        let modes = stack(.horizontal, spacing: 8, tiles)
        modes.distribution = .fillEqually
        addWide(modes)

        chips = Self.presets.map { minutes in
            let title = minutes == 0 ? "" : minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
            let button = PanelButton(.chip, title, symbol: minutes == 0 ? "infinity" : nil) { [weak self] in self?.start(minutes) }
            button.toolTip = "Keep awake \(Self.longLabel(minutes))"
            button.spoken.setAccessibilityLabel(button.toolTip)
            return (minutes, button)
        }
        let presets = stack(.horizontal, spacing: 5, chips.map(\.button))
        presets.distribution = .fillEqually
        let durations = stack(.vertical, spacing: 8, [presets, endTimeCard, endTimeButton])
        for view in [presets, endTimeCard] { view.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true }
        endTimeCard.isHidden = true
        addWide(durations)

        mainButton.keyEquivalent = "\r"
        addWide(mainButton)
        addArrangedSubview(stack(.horizontal, spacing: 7, [batterySymbol, batteryText]))

        observe { [weak self] in self?.render() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        let session = controller.session
        for tile in tiles { tile.isSelected = tile.brew == brew }
        for (minutes, button) in chips {
            button.tint = brew.accent
            button.isSelected = isSelected(minutes)
        }
        endTimeStart.tint = brew.accent
        mainButton.title = session == nil ? "Keep Awake \(Self.longLabel(preferences.minutes))" : "Let It Sleep"
        mainButton.tint = session == nil ? brew.accent : nil

        let power = controller.power
        batterySymbol.superview?.isHidden = power.batteryLevel == nil
        batterySymbol.image = NSImage(systemSymbolName: power.onBattery ? "battery.50percent" : "powerplug", accessibilityDescription: nil)
        batteryText.stringValue = power.onBattery
            ? "Battery at \(power.batteryLevel ?? 0)%. Stops at \(preferences.batteryLimit)%."
            : "Plugged in. On battery, stops at \(preferences.batteryLimit)%."

        detail.stringValue = statusDetail
        showNotice()
        showTime()
        countSeconds(until: session?.endsAt)
        onContentChange()
    }

    // MARK: Status

    private func showTime() {
        if let end = controller.session?.endsAt {
            // A timer can fire a moment early. Then the old number must not stay for another second.
            let seconds = max((end.timeIntervalSinceNow - 0.05).rounded(.up), 0)
            time.stringValue = Duration.seconds(seconds)
                .formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
        } else {
            time.stringValue = controller.session == nil ? "Off" : "Awake"
        }
        cup.show(level: controller.session?.fractionLeft(at: .now) ?? 0, isStrong: brew == .strong)
    }

    private func countSeconds(until end: Date?) {
        secondTimer?.invalidate()
        guard let end else { return }
        let next = end.addingTimeInterval(-end.timeIntervalSinceNow.rounded(.down))
        let timer = Timer(fire: next, interval: 1, repeats: true) { [weak self] timer in
            // The page goes away when the panel closes.
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.showTime() }
        }
        RunLoop.main.add(timer, forMode: .common)
        secondTimer = timer
    }

    private var statusDetail: String {
        guard let session = controller.session else {
            if let reason = controller.lastStop?.explanation { return "Stopped. \(reason)." }
            return "Your Mac sleeps as usual"
        }
        guard let end = session.endsAt else { return "Until you stop it" }
        return Calendar.current.isDateInToday(end)
            ? "Awake until \(end.formatted(date: .omitted, time: .shortened))"
            : "Awake until \(end.formatted(.dateTime.weekday(.wide).hour().minute()))"
    }

    // MARK: Duration

    private func start(_ minutes: Int) {
        preferences.minutes = minutes
        controller.start(preferences.steep, brew: brew)
    }

    /// While running, a chip is lit only if it describes the running session.
    private func isSelected(_ minutes: Int) -> Bool {
        guard let session = controller.session else { return preferences.minutes == minutes }
        guard let end = session.endsAt else { return minutes == 0 }
        return minutes > 0 && abs(end.timeIntervalSince(session.startedAt) - Double(minutes * 60)) < 1
    }

    private static func longLabel(_ minutes: Int) -> String {
        guard minutes > 0 else { return "until you stop it" }
        return "for " + Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    private func makeEndTimeCard() -> NSView {
        endTime.datePickerStyle = .textField
        endTime.datePickerElements = .hourMinute
        endTime.spoken.setAccessibilityLabel("Awake until")
        endTimeStart.widthAnchor.constraint(equalToConstant: 64).isActive = true
        let row = stack(.horizontal, spacing: 8, [label("Awake until"), endTime, NSView(), endTimeStart])
        row.widthAnchor.constraint(equalToConstant: Self.contentWidth - 24).isActive = true
        return Card(spacing: 0, insets: NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12), [row])
    }

    private func chooseEndTime() {
        endTime.dateValue = .now.addingTimeInterval(3600)
        setChoosingTime(true)
    }

    private func startUntilEndTime() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: endTime.dateValue)
        let end = Calendar.current.nextDate(after: .now, matching: parts, matchingPolicy: .nextTime) ?? endTime.dateValue
        if controller.start(.until(end), brew: brew) { setChoosingTime(false) }
    }

    private func setChoosingTime(_ isChoosing: Bool) {
        endTimeCard.isHidden = !isChoosing
        endTimeButton.isHidden = isChoosing
        onContentChange()
    }

    // MARK: Problems

    private func showNotice() {
        let state = (controller.problem, controller.isSleepDisabledElsewhere, controller.isAskingPermission)
        guard state != noticeState else { return }
        noticeState = state
        notice?.removeFromSuperview()
        notice = makeNotice()
        guard let notice else { return }
        insertArrangedSubview(notice, at: 2)
        notice.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true
    }

    private func makeNotice() -> NSView? {
        let isAsking = controller.isAskingPermission
        func button(_ title: String, isProminent: Bool = false, _ action: @escaping () -> Void) -> PanelButton {
            let button = PanelButton(.chip, isProminent && isAsking ? "Waiting…" : title, tint: Brew.strong.accent,
                                     isSelected: isProminent, onClick: action)
            button.isEnabled = !(isProminent && isAsking)
            return button
        }
        let ok = { [controller] in button("OK") { [controller] in controller.dismissProblem() } }
        let restore = { [controller] in button("Turn Sleep Back On", isProminent: true) { [controller] in Task { await controller.restoreSleep() } } }

        switch controller.problem {
        case .needsPermission:
            return Self.notice("lock.open", "Allow Strong mode?",
                               "An administrator has to approve this once. Teatime can then switch lid sleep off and on, and nothing else.",
                               [button("Not Now") { [controller] in controller.dismissProblem() },
                                button("Allow…", isProminent: true) { [controller] in Task { await controller.allowStrong() } }])
        case .batteryTooLow(let limit):
            return Self.notice("battery.25percent", "Battery too low for Strong",
                               "Strong needs more than \(limit)% battery. Plug in your Mac, or use Light.", [ok()])
        case .tooHot:
            return Self.notice("thermometer.high", "Too hot for Strong", "Let your Mac cool down first, or use Light.", [ok()])
        case .couldNotRestoreSleep:
            return Self.notice("exclamationmark.triangle", "Your Mac still can't sleep",
                               "Teatime couldn't turn sleep back on. Until that's fixed, your Mac keeps running with the lid closed.", [restore()])
        case .failed(let message):
            return Self.notice("exclamationmark.triangle", "That didn't work", message, [ok()])
        case nil:
            guard controller.isSleepDisabledElsewhere else { return nil }
            return Self.notice("moon.zzz", "Sleep is turned off",
                               "Another app or a pmset command did this. Your Mac keeps running even with the lid closed.", [restore()])
        }
    }

    private static func notice(_ symbolName: String, _ title: String, _ text: String, _ buttons: [PanelButton]) -> NSView {
        let row = stack(.horizontal, spacing: 8, buttons)
        row.distribution = .fillEqually
        row.widthAnchor.constraint(equalToConstant: contentWidth - 24).isActive = true
        return Card(spacing: 8, insets: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12), [
            stack(.horizontal, spacing: 8, [symbol(symbolName, .body()), label(title, .body(.semibold))]),
            label(text, .callout(), .secondaryLabelColor, width: contentWidth - 24),
            row,
        ])
    }
}

private final class ModeTile: PanelButton {
    let brew: Brew
    private let icon: NSImageView

    init(_ brew: Brew, onClick: @escaping () -> Void) {
        self.brew = brew
        icon = NSImageView(image: (brew == .light ? MenuBarIcon.light : .strong).image)
        super.init(.tile, tint: brew.accent, onClick: onClick)
        spoken.setAccessibilityLabel("\(brew.name), \(brew.summary)")

        let content = stack(.vertical, spacing: 3, [
            stack(.horizontal, spacing: 6, [icon, label(brew.name, .body(.semibold))]),
            label(brew.summary, .caption(), .secondaryLabelColor),
        ])
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func restyle() {
        super.restyle()
        icon.contentTintColor = isSelected ? brew.accent.blended(withFraction: 0.15, of: .white) : .secondaryLabelColor
    }

    /// The text is a part of the button, for clicks and for VoiceOver.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func accessibilityChildren() -> [Any]? { cell.map { [$0] } }
}
