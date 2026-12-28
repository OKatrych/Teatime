import Foundation
import Observation

@Observable
package final class Preferences {
    package static let batteryLimitRange = 5...50

    @ObservationIgnored private let defaults: UserDefaults

    /// The mode selected in the panel.
    package var brew: Brew { didSet { defaults.set(brew.rawValue, forKey: "brew") } }
    /// The last preset used, in minutes. Zero means no time limit.
    package var minutes: Int { didSet { defaults.set(minutes, forKey: "minutes") } }

    package var batteryLimit: Int { didSet { defaults.set(batteryLimit, forKey: "batteryLimit") } }
    package var stopsInLowPowerMode: Bool { didSet { defaults.set(stopsInLowPowerMode, forKey: "stopsInLowPowerMode") } }
    package var pausesOnUserSwitch: Bool { didSet { defaults.set(pausesOnUserSwitch, forKey: "pausesOnUserSwitch") } }

    package var letsDisplaySleep: Bool { didSet { defaults.set(letsDisplaySleep, forKey: "letsDisplaySleep") } }
    package var startsOnLaunch: Bool { didSet { defaults.set(startsOnLaunch, forKey: "startsOnLaunch") } }
    package var startsWithExternalDisplay: Bool { didSet { defaults.set(startsWithExternalDisplay, forKey: "startsWithExternalDisplay") } }

    package var showsTimeInMenuBar: Bool { didSet { defaults.set(showsTimeInMenuBar, forKey: "showsTimeInMenuBar") } }
    package var clickToggles: Bool { didSet { defaults.set(clickToggles, forKey: "clickToggles") } }

    /// Set while Teatime has lid sleep turned off. If it is still set at launch, the last run
    /// ended without cleaning up.
    package var ownsLidSleep: Bool { didSet { defaults.set(ownsLidSleep, forKey: "ownsLidSleep") } }

    package init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["minutes": 60, "batteryLimit": 20, "stopsInLowPowerMode": true])
        brew = Brew(rawValue: defaults.string(forKey: "brew") ?? "") ?? .light
        minutes = max(defaults.integer(forKey: "minutes"), 0)
        let range = Self.batteryLimitRange
        batteryLimit = min(max(defaults.integer(forKey: "batteryLimit"), range.lowerBound), range.upperBound)
        stopsInLowPowerMode = defaults.bool(forKey: "stopsInLowPowerMode")
        pausesOnUserSwitch = defaults.bool(forKey: "pausesOnUserSwitch")
        letsDisplaySleep = defaults.bool(forKey: "letsDisplaySleep")
        startsOnLaunch = defaults.bool(forKey: "startsOnLaunch")
        startsWithExternalDisplay = defaults.bool(forKey: "startsWithExternalDisplay")
        showsTimeInMenuBar = defaults.bool(forKey: "showsTimeInMenuBar")
        clickToggles = defaults.bool(forKey: "clickToggles")
        ownsLidSleep = defaults.bool(forKey: "ownsLidSleep")
    }

    /// True once. The panel opens by itself then, so a new user sees where the app went.
    package func isFirstLaunch() -> Bool {
        defer { defaults.set(true, forKey: "hasLaunched") }
        return !defaults.bool(forKey: "hasLaunched")
    }

    package var steep: Steep { minutes == 0 ? .indefinite : .minutes(minutes) }
}
