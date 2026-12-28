import Foundation
import IOKit
import IOKit.ps

/// Watches the battery, Low Power Mode, heat and the lid.
package final class PowerMonitor {
    package var onPowerChange: (PowerState) -> Void = { _ in }
    package var onLidChange: (_ isClosed: Bool) -> Void = { _ in }

    /// Nil on a Mac without a lid.
    package static var isLidClosed: Bool? { PowerRoot.flag("AppleClamshellState") }

    private var lastLidClosed: Bool?

    package init() {}

    package static func currentPower() -> PowerState {
        var state = PowerState(
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isOverheating: ProcessInfo.processInfo.thermalState == .critical)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return state }
        state.onBattery = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey

        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = details[kIOPSCurrentCapacityKey] as? Int,
                let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            state.batteryLevel = current * 100 / maximum
        }
        return state
    }

    /// Runs for the life of the app, so nothing is ever unregistered.
    package func start() {
        lastLidClosed = Self.isLidClosed
        let context = Unmanaged.passRetained(self).toOpaque()

        if let source = IOPSNotificationCreateRunLoopSource(
            { context in
                PowerMonitor.onMain(context) { $0.powerChanged() }
            }, context)?.takeRetainedValue()
        {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.powerChanged() }
            }
        }

        guard lastLidClosed != nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        var notification: io_object_t = 0
        IOServiceAddInterestNotification(
            port, root, kIOGeneralInterest,
            { context, _, _, _ in
                // Read the lid flag on every message, so the message type doesn't matter.
                PowerMonitor.onMain(context) { $0.lidMayHaveChanged() }
            }, context, &notification)
        IOObjectRelease(root)
    }

    private func powerChanged() { onPowerChange(Self.currentPower()) }

    private func lidMayHaveChanged() {
        guard let isClosed = Self.isLidClosed, isClosed != lastLidClosed else { return }
        lastLidClosed = isClosed
        onLidChange(isClosed)
    }

    /// Both C callbacks are delivered on the main queue.
    private nonisolated static func onMain(_ context: UnsafeMutableRawPointer?, _ body: @MainActor (PowerMonitor) -> Void) {
        guard let context else { return }
        let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { body(monitor) }
    }
}
