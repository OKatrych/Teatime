import Foundation

/// How hard the Mac is kept awake.
package nonisolated enum Brew: String, CaseIterable, Sendable {
    /// `caffeinate` only. The Mac still sleeps when the lid closes.
    case light
    /// `caffeinate` plus `pmset disablesleep`. The Mac stays awake with the lid closed.
    case strong
}

/// How long to stay awake.
package nonisolated enum Steep: Hashable, Sendable {
    case indefinite
    case seconds(TimeInterval)
    case until(Date)

    package static func minutes(_ minutes: Int) -> Steep { .seconds(TimeInterval(minutes) * 60) }

    package func end(from start: Date) -> Date? {
        switch self {
        case .indefinite: nil
        case .seconds(let seconds): start.addingTimeInterval(seconds)
        case .until(let date): date
        }
    }
}

package nonisolated struct Session: Equatable, Sendable {
    package enum Origin: Sendable { case user, externalDisplay }

    package var brew: Brew
    package var startedAt: Date
    package var endsAt: Date?
    package var origin: Origin = .user
    /// True when the user started a light session with the battery already below the limit.
    /// They asked for it knowingly, so the limit doesn't stop it.
    package var ignoresBatteryLimit = false

    /// Time left as 0...1. An open-ended session is always full.
    package func fractionLeft(at now: Date) -> Double {
        guard let endsAt else { return 1 }
        let total = endsAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 0 }
        return min(max(endsAt.timeIntervalSince(now) / total, 0), 1)
    }
}

package nonisolated enum StopReason: Equatable, Sendable {
    case user
    case quit
    case timerEnded
    case lowBattery(Int)
    case lowPowerMode
    case overheating
    case displayDisconnected
    case userSwitched
    /// `caffeinate` died, or something else turned lid sleep back on.
    case interrupted

    /// Why the session ended, or nil when the user did it and already knows.
    package var explanation: String? {
        switch self {
        case .user, .quit, .userSwitched: nil
        case .timerEnded: "The timer ended"
        case .lowBattery(let level): "Battery reached \(level)%"
        case .lowPowerMode: "Low Power Mode turned on"
        case .overheating: "Your Mac got too hot"
        case .displayDisconnected: "The external display was disconnected"
        case .interrupted: "Another process interrupted Teatime"
        }
    }
}

/// Something that needs the user's attention.
package nonisolated enum Problem: Equatable, Sendable {
    case needsPermission
    case batteryTooLow(limit: Int)
    case tooHot
    case couldNotRestoreSleep
    case failed(String)
}
