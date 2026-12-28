import SwiftUI

struct SettingsPage: View {
    let controller: AwakeController
    @Bindable var preferences: Preferences
    let loginItem: any LoginItemControlling
    let goBack: () -> Void

    @State private var opensAtLogin = false
    @State private var loginProblem: String?

    var body: some View {
        VStack(spacing: 14) {
            PageHeader(title: "Settings") {
                IconButton(title: "Back", symbol: "chevron.left", action: goBack)
                    .keyboardShortcut("[")
                Spacer()
            }

            section("Start") {
                row("Open at login", detail: loginProblem, isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                row("Keep awake when Teatime opens", isOn: $preferences.startsOnLaunch)
                row("Keep awake with an external display", detail: "Automatic starts always use Light.",
                    isOn: $preferences.startsWithExternalDisplay)
                    .onChange(of: preferences.startsWithExternalDisplay) { controller.externalDisplayPreferenceChanged() }
            }

            section("Stop") {
                batteryLimit
                row("When Low Power Mode turns on", isOn: $preferences.stopsInLowPowerMode)
                row("Pause when switching users", isOn: $preferences.pausesOnUserSwitch)
            }

            section("General") {
                row("Let the display sleep", isOn: $preferences.letsDisplaySleep)
                    .onChange(of: preferences.letsDisplaySleep) { controller.displayPreferenceChanged() }
                row("Show time left in the menu bar", isOn: $preferences.showsTimeInMenuBar)
                row("Click the icon to start and stop",
                    detail: preferences.clickToggles ? "Right-click opens this panel." : "For now, right-click does this.",
                    isOn: $preferences.clickToggles)
            }

            if controller.isPermissionInstalled {
                HStack {
                    Text("Strong mode is allowed")
                    Spacer()
                    Button("Remove…") { Task { await controller.removePermission() } }
                        .disabled(controller.isAskingPermission)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
                .card()
            }

            Button("Quit Teatime") { NSApp.terminate(nil) }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut("q")
        }
        .padding(16)
        .onAppear(perform: readLoginItem)
    }

    private var batteryLimit: some View {
        VStack(spacing: 4) {
            HStack {
                Text("At low battery")
                Spacer()
                Text("\(preferences.batteryLimit)%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { Double(preferences.batteryLimit) },
                               set: { preferences.batteryLimit = Int($0.rounded()) }),
                in: Double(Preferences.batteryLimitRange.lowerBound)...Double(Preferences.batteryLimitRange.upperBound)
            ) {
                Text("Battery limit")
            } onEditingChanged: { isEditing in
                // Only when the drag ends, so passing over the current level doesn't stop anything.
                if !isEditing { controller.limitsChanged() }
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(Brew.light.accent)
        }
        .padding(.vertical, 8)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                Group(subviews: content()) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider() }
                        row
                    }
                }
            }
            .padding(.horizontal, 12)
            .card()
        }
    }

    private func row(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(Brew.light.accent)
        .frame(minHeight: 34)
        .padding(.vertical, detail == nil ? 0 : 4)
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            try loginItem.setEnabled(isOn)
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
        readLoginItem()
    }

    private func readLoginItem() {
        opensAtLogin = loginItem.isEnabled
        if loginItem.needsApproval { loginProblem = "Approve Teatime in System Settings > Login Items." }
    }
}
