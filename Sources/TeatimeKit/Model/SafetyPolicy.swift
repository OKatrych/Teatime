/// Power facts that decide whether staying awake is still a good idea.
package nonisolated struct PowerState: Equatable, Sendable {
    package var onBattery = false
    /// Nil on a Mac without a battery.
    package var batteryLevel: Int?
    package var lowPowerMode = false
    package var isOverheating = false

    package init(onBattery: Bool = false, batteryLevel: Int? = nil,
                 lowPowerMode: Bool = false, isOverheating: Bool = false) {
        self.onBattery = onBattery
        self.batteryLevel = batteryLevel
        self.lowPowerMode = lowPowerMode
        self.isOverheating = isOverheating
    }

    package func isAtOrBelow(_ limit: Int) -> Bool {
        guard onBattery, let batteryLevel else { return false }
        return batteryLevel <= limit
    }
}

package nonisolated enum SafetyPolicy {
    /// Decides whether a running session has to end.
    ///
    /// A strong session has no exceptions to the battery limit: with the lid closed, nobody
    /// sees the battery run flat. Low Power Mode only counts at the moment it turns on, so a
    /// session that was started on purpose in Low Power Mode keeps running.
    package static func reasonToStop(
        _ session: Session,
        was old: PowerState,
        now new: PowerState,
        batteryLimit: Int,
        stopsInLowPowerMode: Bool
    ) -> StopReason? {
        if session.brew == .strong, new.isOverheating { return .overheating }
        if new.isAtOrBelow(batteryLimit), session.brew == .strong || !session.ignoresBatteryLimit {
            return .lowBattery(new.batteryLevel ?? batteryLimit)
        }
        if stopsInLowPowerMode, new.onBattery, new.lowPowerMode, !old.lowPowerMode {
            return .lowPowerMode
        }
        return nil
    }
}
