import DeviceActivity
import Foundation

/// Runs at every window's start and end even when Morning Focus is not open: the routine window
/// (start time to the safety release) and a "Try it now" run.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        // Anything but the routine window (a trial, a leftover window of the old timed lock) is
        // judged as of now.
        Enforcer.sync(edge: activity == .routine)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        // The end callback can land a moment before the end time.
        Enforcer.sync(edge: activity == .routine || activity == .routineTrial)
    }
}
