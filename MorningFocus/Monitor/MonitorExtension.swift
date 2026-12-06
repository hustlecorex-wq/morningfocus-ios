import DeviceActivity
import Foundation

/// Runs at every window's start and end even when Morning Focus is not open: the morning lock
/// (04:00 to 10:00), its release window, the routine window (start time to the safety release)
/// and a "Try it now" run.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        switch activity {
        case .focus:
            Enforcer.sync(at: Date(), assumeWindow: true)
        case .routine:
            Enforcer.sync(at: Date(), routineEdge: true)
        default:
            // The release window or a trial: re-judge everything from the stored state.
            Enforcer.sync(at: Date())
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        switch activity {
        case .focus:
            Enforcer.endOfWindow(at: Date())
        case .routine:
            Enforcer.sync(at: Date(), routineEdge: true)
        case .routineTrial:
            // The end callback can land a moment before the trial's end time.
            Enforcer.syncRoutine(at: Date().addingTimeInterval(120))
        default:
            Enforcer.sync(at: Date())
        }
    }
}
