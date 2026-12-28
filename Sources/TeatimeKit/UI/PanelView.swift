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

    package init(
        controller: AwakeController, preferences: Preferences,
        loginItem: any LoginItemControlling, page: Page = .main
    ) {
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
        let view: PageView =
            switch page {
            case .main: MainPage(controller: controller, preferences: preferences) { [weak self] in self?.show(.settings) }
            case .settings:
                SettingsPage(controller: controller, preferences: preferences, loginItem: loginItem) { [weak self] in self?.show(.main) }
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

/// Has the same height in every state, so nothing moves away from the pointer.
private final class MainPage: PageView {
    private enum Layout: Equatable {
        case times
        case running(canExtend: Bool)
        /// Without a problem, it's about sleep that another app turned off.
        case notice(Problem?, isAsking: Bool)

        var isNotice: Bool { if case .notice = self { true } else { false } }
        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    private static let height: CGFloat = 368
    private static let smallHeadHeight: CGFloat = 66
    private static let presets = [15, 30, 60, 120, 300, 0]

    private let controller: AwakeController
    private let preferences: Preferences
    private let openSettings: () -> Void

    private let isAnimated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private lazy var cup = TeacupView(isAnimated: isAnimated)
    private let title = label("", .title(), width: contentWidth)
    private let detail = label("", .body(), .dim, width: contentWidth)
    private lazy var text = stack(.vertical, spacing: 2, [title, detail])
    private let head = NSView()
    private lazy var smallHead = [
        head.heightAnchor.constraint(equalToConstant: Self.smallHeadHeight),
        text.leadingAnchor.constraint(equalTo: head.leadingAnchor, constant: 84),
        text.centerYAnchor.constraint(equalTo: head.centerYAnchor),
    ]
    private lazy var bigHead = [
        head.heightAnchor.constraint(equalToConstant: 172),
        text.centerXAnchor.constraint(equalTo: head.centerXAnchor),
        text.topAnchor.constraint(equalTo: head.topAnchor, constant: 128),
    ]

    private var layout: Layout?
    private var section: NSView?
    private var settledAt = Date.distantPast
    private var ignoresOtherApp = false
    private var secondTimer: Timer?

    private let endTime = TimeField()
    private lazy var lidSwitch = SwitchRow(
        "Also with the lid closed", "Keep your Mac on a desk, not in a bag.",
        width: Self.contentWidth
    ) { [controller] in controller.select($0 ? .strong : .light) }
    private lazy var screenSwitch = SwitchRow(
        "Let the screen turn off", "Good for downloads and long jobs.",
        width: Self.contentWidth
    ) { [preferences, controller] in
        preferences.letsDisplaySleep = $0
        controller.displayPreferenceChanged()
    }
    private lazy var switches = stack(.vertical, spacing: 0, [separator(width: Self.contentWidth), lidSwitch, screenSwitch])
    private lazy var moreMenu = makeMoreMenu()
    private lazy var moreButton: PanelButton = PanelButton(.icon, symbol: "ellipsis", hint: "Settings and Quit") { [weak self] in
        guard let self else { return }
        moreMenu.popUp(
            positioning: nil, at: NSPoint(x: moreButton.bounds.maxX - moreMenu.size.width, y: moreButton.bounds.maxY + 4), in: moreButton)
    }

    private var brew: Brew { controller.session?.brew ?? preferences.brew }

    init(controller: AwakeController, preferences: Preferences, openSettings: @escaping () -> Void) {
        self.controller = controller
        self.preferences = preferences
        self.openSettings = openSettings
        super.init()
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true

        for view in [cup, text] {
            view.translatesAutoresizingMaskIntoConstraints = false
            head.addSubview(view)
        }
        text.wantsLayer = true
        NSLayoutConstraint.activate([
            head.widthAnchor.constraint(equalToConstant: Self.contentWidth),
            cup.topAnchor.constraint(equalTo: head.topAnchor),
            cup.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            cup.trailingAnchor.constraint(equalTo: head.trailingAnchor),
        ])
        switches.setCustomSpacing(6, after: switches.arrangedSubviews[0])
        for view in [head, switches, moreButton] { pin(view) }
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            head.centerXAnchor.constraint(equalTo: centerXAnchor),
            switches.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            switches.centerXAnchor.constraint(equalTo: centerXAnchor),
            moreButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            moreButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])

        endTime.datePickerStyle = .textField
        endTime.datePickerElements = .hourMinute
        endTime.spoken.setAccessibilityLabel("Until a set time")
        // The first half hour that is at least an hour away.
        endTime.dateValue = Date(
            timeIntervalSinceReferenceDate: ((Date.now.timeIntervalSinceReferenceDate + 3600) / 1800).rounded(.up) * 1800)
        endTime.onReturn = { [weak self] in self?.startUntilEndTime() }

        observe { [weak self] in self?.render() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        let session = controller.session
        if controller.problem != nil || controller.isSleepDisabledElsewhere && !ignoresOtherApp {
            show(.notice(controller.problem, isAsking: controller.isAskingPermission))
        } else if let session {
            show(.running(canExtend: session.endsAt != nil))
        } else {
            show(.times)
        }
        lidSwitch.show(brew == .strong)
        screenSwitch.show(preferences.letsDisplaySleep)
        showStatus()
        countSeconds(until: session?.endsAt)
    }

    // MARK: Layout

    /// Not as a part of the stack, which would spread the free space between its views.
    private func pin(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
    }

    private func show(_ next: Layout) {
        guard next != layout else { return }
        let previous = layout
        layout = next

        section?.removeFromSuperview()
        let section =
            switch next {
            case .times: makeTimes()
            case .running(let canExtend): makeRunning(canExtend: canExtend)
            case .notice(let problem, let isAsking): makeNotice(problem, isAsking: isAsking)
            }
        self.section = section
        pin(section)
        section.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 14).isActive = true
        section.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
        switches.isHidden = next.isNotice

        let isBig = next.isRunning
        NSLayoutConstraint.deactivate(isBig ? smallHead : bigHead)
        NSLayoutConstraint.activate(isBig ? bigHead : smallHead)
        text.alignment = isBig ? .centerX : .leading
        title.font = .title(isBig ? 20 : 17)
        // Beside the small cup, the title ends before the button in the corner.
        title.preferredMaxLayoutWidth = isBig ? Self.contentWidth : 176
        detail.preferredMaxLayoutWidth = isBig ? Self.contentWidth : 204
        for label in [title, detail] { label.alignment = isBig ? .center : .natural }
        cup.place(isBig ? CGAffineTransform(translationX: 64, y: 0) : CGAffineTransform(a: 0.47, b: 0, c: 0, d: 0.47, tx: -6, ty: 4))

        guard let previous, window != nil, !(previous.isNotice && next.isNotice) else { return }
        settledAt = .now + 0.4
        if isAnimated { for view in [text, section] { fadeInAfterTheCup(view) } }
    }

    private func fadeInAfterTheCup(_ view: NSView) {
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.beginTime = CACurrentMediaTime() + 0.28
        fade.duration = 0.22
        fade.fillMode = .backwards
        view.layer?.add(fade, forKey: "fade")
    }

    /// The second click of a double-click must not reach a button that just replaced the first one.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view != nil && Date.now < settledAt ? self : view
    }

    // MARK: Status

    private func showStatus() {
        let session = controller.session
        let (newTitle, newDetail) = status
        // Runs every second, but the text rarely changes.
        if title.stringValue != newTitle { title.stringValue = newTitle }
        if detail.stringValue != newDetail { detail.stringValue = newDetail }
        cup.show(
            level: session?.fractionLeft(at: .now) ?? 0,
            isStrong: brew == .strong && controller.problem != .needsPermission)
    }

    private var status: (title: String, detail: String) {
        guard let session = controller.session else {
            if controller.isSleepDisabledElsewhere || controller.problem == .couldNotRestoreSleep {
                return ("Teatime is off", "Your Mac can't sleep.")
            }
            if let reason = controller.lastStop?.explanation { return ("Teatime stopped", "\(reason).") }
            return ("Teatime is off", "Your Mac sleeps as usual.")
        }
        guard let end = session.endsAt else { return ("Awake", "Until you stop it") }
        let time =
            Calendar.current.isDateInToday(end)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return ("Awake until \(time)", "\(Self.timeLeft(until: end)) left")
    }

    /// The cup empties a little every second.
    private func countSeconds(until end: Date?) {
        secondTimer?.invalidate()
        guard let end else { return }
        let next = end.addingTimeInterval(-end.timeIntervalSinceNow.rounded(.down))
        let timer = Timer(fire: next, interval: 1, repeats: true) { [weak self] timer in
            // The page goes away when the panel closes.
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.showStatus() }
        }
        RunLoop.main.add(timer, forMode: .common)
        secondTimer = timer
    }

    private static func timeLeft(until end: Date) -> String {
        let minutes = StatusItemController.minutesLeft(until: end, now: .now)
        let parts = [minutes >= 60 ? "\(minutes / 60) h" : nil, minutes < 60 || minutes % 60 > 0 ? "\(minutes % 60) min" : nil]
        return parts.compactMap(\.self).joined(separator: " ")
    }

    // MARK: Off

    private func makeTimes() -> NSView {
        let tiles = Self.presets.map { minutes in
            let isLast = minutes == preferences.minutes
            let title = minutes == 0 ? "No limit" : minutes < 60 ? "\(minutes) min" : Self.wide(minutes)
            let tile = PanelButton(
                .tile, title, fill: isLast ? .accent : .faint,
                hint: minutes == 0 ? "Keep awake until you stop it" : "Keep awake for \(Self.wide(minutes))"
            ) { [weak self] in
                self?.start(minutes)
            }
            if isLast { tile.keyEquivalent = "\r" }
            return tile
        }
        let rows = [tiles[..<3], tiles[3...]].map { Self.row(Array($0)) }
        let start = PanelButton(.chip, "Start", hint: "Keep awake until the set time") { [weak self] in self?.startUntilEndTime() }
        start.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let until = stack(.horizontal, spacing: 8, [label("Until a set time"), NSView(), endTime, start])
        until.heightAnchor.constraint(equalToConstant: 32).isActive = true
        until.widthAnchor.constraint(equalToConstant: Self.contentWidth).isActive = true

        let section = stack(.vertical, spacing: 8, rows + [until])
        section.setCustomSpacing(14, after: rows[1])
        return section
    }

    private static func wide(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    private static func row(_ buttons: [PanelButton]) -> NSStackView {
        let row = stack(.horizontal, spacing: 8, buttons)
        row.distribution = .fillEqually
        row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        return row
    }

    private func start(_ minutes: Int) {
        preferences.minutes = minutes
        controller.start(preferences.steep, brew: brew)
    }

    private func startUntilEndTime() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: endTime.dateValue)
        let end = Calendar.current.nextDate(after: .now, matching: parts, matchingPolicy: .nextTime) ?? endTime.dateValue
        controller.start(.until(end), brew: brew)
    }

    // MARK: Running

    private func makeRunning(canExtend: Bool) -> NSView {
        let stop = PanelButton(.pill, "Let It Sleep", fill: .ink) { [controller] in controller.stop(.user) }
        stop.keyEquivalent = "\r"
        let extensions = (canExtend ? [30, 60] : []).map { minutes in
            PanelButton(.pill, minutes == 30 ? "+30 min" : "+1 hour", hint: "Add \(Self.wide(minutes))") { [controller] in
                controller.extend(byMinutes: minutes)
            }
        }
        let row = Self.row(extensions + [stop])
        row.distribution = .fill
        for button in extensions { stop.widthAnchor.constraint(equalTo: button.widthAnchor, multiplier: 1.5).isActive = true }
        return row
    }

    // MARK: Notices

    private func makeNotice(_ problem: Problem?, isAsking: Bool) -> NSView {
        func button(_ title: String, fill: PanelButton.Fill = .faint, _ action: @escaping () -> Void) -> PanelButton {
            PanelButton(.pill, title, fill: fill, onClick: action)
        }
        /// For actions that can show the administrator prompt.
        func mainButton(_ title: String, _ action: @escaping (AwakeController) async -> Void) -> PanelButton {
            let button = button(isAsking ? "Waiting…" : title, fill: .accent) { [controller] in Task { await action(controller) } }
            button.isEnabled = !isAsking
            return button
        }
        let ok = button("OK") { [controller] in controller.dismissProblem() }

        switch problem {
        case .needsPermission:
            let facts = [
                ("thermometer.high", "A closed Mac can overheat in a bag."),
                ("battery.25percent", "Teatime stops at \(preferences.batteryLimit)% battery."),
                ("lock", "An administrator approves this once."),
            ].map { name, fact in
                let icon = symbol(name, .systemFont(ofSize: 17), .amberSymbol)
                icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
                let row = stack(.horizontal, spacing: 10, [icon, label(fact)])
                row.heightAnchor.constraint(equalToConstant: 36).isActive = true
                return row
            }
            let question = label("Stay awake with the lid closed?", .title(), width: Self.contentWidth)
            let content = stack(.vertical, spacing: 4, [question] + facts)
            content.alignment = .leading
            return Self.notice(
                content, isCentered: false,
                [
                    button("Not Now") { [controller] in controller.select(.light) },
                    mainButton("Allow…") { await $0.allowStrong() },
                ])
        case .batteryTooLow:
            return Self.notice("battery.25percent", "Battery too low", "To stay awake with the lid closed, plug in your Mac.", [ok])
        case .tooHot:
            return Self.notice("thermometer.high", "Your Mac is too hot", "To stay awake with the lid closed, let it cool down.", [ok])
        case .couldNotRestoreSleep:
            return Self.notice(
                "exclamationmark.triangle", "Sleep is still off", "Don't put your Mac in a bag yet.",
                [mainButton("Try Again") { await $0.restoreSleep() }])
        case .failed(let message):
            return Self.notice("exclamationmark.triangle", "That didn't work", message, [ok])
        case nil:
            let notNow = button("Not Now") { [weak self] in
                self?.ignoresOtherApp = true
                self?.render()
            }
            return Self.notice(
                "moon.zzz", "Another app turned sleep off", "Your Mac stays awake, even with the lid closed.",
                [notNow, mainButton("Turn Sleep On") { await $0.restoreSleep() }])
        }
    }

    private static func notice(_ symbolName: String, _ title: String, _ text: String, _ buttons: [PanelButton]) -> NSView {
        let icon = symbol(symbolName, .systemFont(ofSize: 30), .amberSymbol)
        let labels = [label(title, .title(), width: contentWidth), label(text, .body(), .dim, width: 230)]
        for label in labels { label.alignment = .center }
        // A message from macOS can be long.
        labels[1].maximumNumberOfLines = 7
        let content = stack(.vertical, spacing: 4, [icon] + labels)
        content.setCustomSpacing(12, after: icon)
        return notice(content, isCentered: true, buttons)
    }

    /// Fills the space down to the edge of the panel, with the buttons at the bottom.
    private static func notice(_ content: NSView, isCentered: Bool, _ buttons: [PanelButton]) -> NSView {
        buttons.last?.keyEquivalent = "\r"
        let notice = NSView()
        let row = row(buttons)
        for view in [content, row] {
            view.translatesAutoresizingMaskIntoConstraints = false
            notice.addSubview(view)
        }
        let space = NSLayoutGuide()
        notice.addLayoutGuide(space)
        NSLayoutConstraint.activate(
            [
                notice.widthAnchor.constraint(equalToConstant: contentWidth),
                notice.heightAnchor.constraint(equalToConstant: height - 32 - smallHeadHeight - 14),
                row.bottomAnchor.constraint(equalTo: notice.bottomAnchor),
                space.topAnchor.constraint(equalTo: notice.topAnchor),
                space.bottomAnchor.constraint(equalTo: row.topAnchor),
            ]
                + (isCentered
                    ? [
                        content.centerXAnchor.constraint(equalTo: notice.centerXAnchor),
                        content.centerYAnchor.constraint(equalTo: space.centerYAnchor),
                    ]
                    : [
                        content.leadingAnchor.constraint(equalTo: notice.leadingAnchor),
                        content.topAnchor.constraint(equalTo: notice.topAnchor),
                    ]))
        return notice
    }

    // MARK: Menu

    private func makeMoreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(settingsChosen), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Teatime", action: #selector(NSApplication.terminate), keyEquivalent: "q").target = NSApp
        return menu
    }

    @objc private func settingsChosen() { openSettings() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        moreMenu.performKeyEquivalent(with: event) || super.performKeyEquivalent(with: event)
    }
}

private final class TimeField: NSDatePicker {
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\r" { onReturn() } else { super.keyDown(with: event) }
    }
}
