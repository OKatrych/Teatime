import SwiftUI

package struct PanelView: View {
    package enum Page { case main, settings }

    let controller: AwakeController
    let preferences: Preferences
    let loginItem: any LoginItemControlling
    @State private var page: Page

    package static let width: CGFloat = 320

    package init(controller: AwakeController, preferences: Preferences,
                 loginItem: any LoginItemControlling, page: Page = .main) {
        self.controller = controller
        self.preferences = preferences
        self.loginItem = loginItem
        _page = State(initialValue: page)
    }

    package var body: some View {
        Group {
            switch page {
            case .main:
                MainPage(controller: controller, preferences: preferences) { page = .settings }
                    .transition(.opacity)
            case .settings:
                SettingsPage(controller: controller, preferences: preferences, loginItem: loginItem) { page = .main }
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.2), value: page)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PageHeader<Accessory: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        ZStack {
            Text(title).font(.headline)
            HStack { accessory }
        }
        .frame(height: 28)
    }
}

struct IconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            // The circle belongs to the label, because clicks outside the label do nothing.
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(.primary.opacity(isHovered ? 0.1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
    }
}

private struct MainPage: View {
    let controller: AwakeController
    let preferences: Preferences
    let openSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isChoosingTime = false
    @State private var endTime = Date.now.addingTimeInterval(3600)

    private static let presets = [15, 30, 60, 120, 300, 0]
    private var brew: Brew { controller.session?.brew ?? preferences.brew }

    var body: some View {
        VStack(spacing: 14) {
            PageHeader(title: "Teatime") {
                Spacer()
                IconButton(title: "Settings", symbol: "gearshape", action: openSettings)
            }
            VStack(spacing: 6) {
                cup
                status
            }
            attention
            modePicker
            durations
            mainButton
            footer
        }
        .padding(16)
        .animation(.smooth(duration: 0.25), value: controller.problem)
        .animation(.smooth(duration: 0.25), value: isChoosingTime)
        .background {
            // Command-Q works on this page too, although the visible button is in Settings.
            Button("Quit Teatime") { NSApp.terminate(nil) }
                .keyboardShortcut("q").opacity(0).accessibilityHidden(true)
        }
    }

    private var cup: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let level = controller.session?.fractionLeft(at: timeline.date) ?? 0
            TeacupView(level: level, strength: brew == .strong ? 1 : 0, isAnimated: !reduceMotion)
                // Not `value: level`: that changes every second, so an animation would always be running.
                .animation(reduceMotion ? nil : .smooth(duration: 0.9), value: controller.session?.startedAt)
                .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: brew)
        }
        .contentShape(.rect)
        .onTapGesture { controller.toggle() }
        .accessibilityHidden(true)
    }

    private var status: some View {
        VStack(spacing: 2) {
            Group {
                if let session = controller.session {
                    if let end = session.endsAt {
                        Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                            .monospacedDigit()
                    } else {
                        Text("Awake")
                    }
                } else {
                    Text("Off")
                }
            }
            .font(.system(size: 34, weight: .semibold, design: .rounded))
            Text(statusDetail)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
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

    // MARK: Mode

    private var modePicker: some View {
        HStack(spacing: 8) {
            ForEach(Brew.allCases, id: \.self) { option in
                ModeTile(brew: option, isSelected: brew == option) {
                    preferences.brew = option
                    if controller.session != nil { controller.switchBrew(to: option) }
                }
            }
        }
    }

    // MARK: Duration

    private var durations: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Self.presets, id: \.self) { minutes in
                    Button { start(minutes) } label: {
                        if minutes == 0 {
                            Image(systemName: "infinity")
                        } else {
                            Text(Self.shortLabel(minutes))
                        }
                    }
                    .buttonStyle(ChipButtonStyle(isSelected: isSelected(minutes), tint: brew.accent))
                    .accessibilityLabel("Keep awake \(Self.longLabel(minutes))")
                    .accessibilityAddTraits(isSelected(minutes) ? .isSelected : [])
                    .help("Keep awake \(Self.longLabel(minutes))")
                }
            }
            if isChoosingTime {
                HStack(spacing: 8) {
                    DatePicker("Awake until", selection: $endTime, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.field)
                    Spacer(minLength: 0)
                    Button("Start") {
                        if controller.start(.until(nextOccurrence(of: endTime)), brew: brew) { isChoosingTime = false }
                    }
                    .buttonStyle(ChipButtonStyle(isSelected: true, tint: brew.accent))
                    .frame(width: 64)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .card()
            } else {
                Button("Choose an end time…") {
                    endTime = .now.addingTimeInterval(3600)
                    isChoosingTime = true
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
    }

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

    private func nextOccurrence(of time: Date) -> Date {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.nextDate(after: .now, matching: parts, matchingPolicy: .nextTime) ?? time
    }

    private static func shortLabel(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }

    private static func longLabel(_ minutes: Int) -> String {
        guard minutes > 0 else { return "until you stop it" }
        return "for " + Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    // MARK: Main button and footer

    private var mainButton: some View {
        Button(controller.session == nil ? "Keep Awake \(Self.longLabel(preferences.minutes))" : "Let It Sleep") {
            controller.toggle()
        }
        .buttonStyle(PrimaryButtonStyle(tint: controller.session == nil ? brew.accent : nil))
        .keyboardShortcut(.defaultAction)
    }

    @ViewBuilder private var footer: some View {
        if let level = controller.power.batteryLevel {
            Label(controller.power.onBattery
                    ? "Battery at \(level)%. Stops at \(preferences.batteryLimit)%."
                    : "Plugged in. On battery, stops at \(preferences.batteryLimit)%.",
                  systemImage: controller.power.onBattery ? "battery.50percent" : "powerplug")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Problems

    @ViewBuilder private var attention: some View {
        switch controller.problem {
        case .needsPermission:
            Notice(symbol: "lock.open", title: "Allow Strong mode?",
                   text: "An administrator has to approve this once. Teatime can then switch lid sleep off and on, and nothing else.") {
                Button("Not Now") { controller.dismissProblem() }
                    .buttonStyle(ChipButtonStyle(tint: brew.accent))
                Button(controller.isAskingPermission ? "Waiting…" : "Allow…") { Task { await controller.allowStrong() } }
                    .buttonStyle(ChipButtonStyle(isSelected: true, tint: Brew.strong.accent))
                    .disabled(controller.isAskingPermission)
            }
        case .batteryTooLow(let limit):
            Notice(symbol: "battery.25percent", title: "Battery too low for Strong",
                   text: "Strong needs more than \(limit)% battery. Plug in your Mac, or use Light.") { dismissButton }
        case .tooHot:
            Notice(symbol: "thermometer.high", title: "Too hot for Strong",
                   text: "Let your Mac cool down first, or use Light.") { dismissButton }
        case .couldNotRestoreSleep:
            Notice(symbol: "exclamationmark.triangle", title: "Your Mac still can't sleep",
                   text: "Teatime couldn't turn sleep back on. Until that's fixed, your Mac keeps running with the lid closed.") { restoreButton }
        case .failed(let message):
            Notice(symbol: "exclamationmark.triangle", title: "That didn't work", text: message) { dismissButton }
        case nil:
            if controller.isSleepDisabledElsewhere {
                Notice(symbol: "moon.zzz", title: "Sleep is turned off",
                       text: "Another app or a pmset command did this. Your Mac keeps running even with the lid closed.") { restoreButton }
            }
        }
    }

    private var dismissButton: some View {
        Button("OK") { controller.dismissProblem() }
            .buttonStyle(ChipButtonStyle(tint: brew.accent))
    }

    private var restoreButton: some View {
        Button(controller.isAskingPermission ? "Waiting…" : "Turn Sleep Back On") { Task { await controller.restoreSleep() } }
            .buttonStyle(ChipButtonStyle(isSelected: true, tint: Brew.strong.accent))
            .disabled(controller.isAskingPermission)
    }
}

private struct ModeTile: View {
    let brew: Brew
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Image(nsImage: MenuBarIcon(brew).image)
                        .foregroundStyle(isSelected ? AnyShapeStyle(brew.accent.mix(with: .white, by: 0.15)) : AnyShapeStyle(.secondary))
                    Text(brew.name).font(.body.weight(.semibold))
                }
                Text(brew.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isSelected ? AnyShapeStyle(brew.accent.opacity(0.16)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.1 : 0.05)),
                        in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isSelected ? AnyShapeStyle(brew.accent.opacity(0.8)) : AnyShapeStyle(.clear), lineWidth: 1.5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct Notice<Actions: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.body.weight(.semibold))
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { actions }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
    }
}

extension MenuBarIcon {
    init(_ brew: Brew) { self = brew == .light ? .light : .strong }
}
