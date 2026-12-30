import Foundation
import ManagedSettings
import DeviceActivity
import FamilyControls

extension ManagedSettingsStore.Name {
    /// The routine's shield, the only one this app puts up.
    static let routine = Self("morningRoutine")
    /// The timed morning lock, removed in 1.2.0. Only named here so it can be cleared.
    static let oldLock = Self("morningFocus")
}

extension DeviceActivityName {
    /// The routine window, e.g. 04:00 to 12:00 every day. Its start puts the routine shield up,
    /// its end is the safety release.
    static let routine = Self("routine")
    /// A one-off window for "Try it now", so the shield comes down at the trial's end even with
    /// the app closed.
    static let routineTrial = Self("routineTrial")
    /// The two windows of the timed lock, removed in 1.2.0. Only named here to be stopped.
    static let oldLock = Self("morningFocus")
    static let oldRelease = Self("morningRelease")
}

/// The one place that decides whether the phone is locked right now, and makes it so.
/// Called by the app (launch, foreground, every routine step) and by the monitor extension
/// (window start and end). Same inputs, same answer, wherever it runs.
///
/// The phone is locked by the morning routine and nothing else: done means open.
enum Enforcer {
    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .routine) }

    /// Shield up while the routine runs and is not done, down otherwise. Returns whether it is up.
    /// `edge`: called at a window's start or end, which can land a moment early, so the routine is
    /// judged two minutes later.
    @discardableResult
    static func sync(at date: Date = Date(), edge: Bool = false) -> Bool {
        retireOldLock()
        let now = edge ? date.addingTimeInterval(120) : date
        promotePendingIfDue(at: now)
        switch Vault.read("routine", as: RoutineRules.self) {
        case .locked:
            // Restarted and not unlocked since: nothing can be read. Leave the shield as it is,
            // the app puts it right the moment it opens.
            return false
        case .missing:
            store.clearAllSettings()
            return false
        case .value(let r):
            ensureScheduled(r)
            if Routine.isActive(r, Routine.today(at: now), at: now) {
                apply(r)
                return true
            }
            store.clearAllSettings()
            return false
        }
    }

    private static func apply(_ r: RoutineRules) {
        let s = store
        s.shield.applicationCategories = .all(except: r.allowed.applicationTokens)
        s.shield.webDomainCategories = .all(except: r.allowed.webDomainTokens)
        // Deleting apps stays possible (set on purpose: builds before 1.2.1 blocked it). No moving
        // the clock past the release.
        s.application.denyAppRemoval = nil
        s.dateAndTime.requireAutomaticDateAndTime = true
    }

    /// A weaker routine change becomes the rules once its 24 hours are up, but never while the
    /// routine holds the phone.
    private static func promotePendingIfDue(at now: Date) {
        guard let p = Vault.routinePending, p.effectiveAt <= now else { return }
        if Routine.isActive(Vault.routine, Routine.today(at: now), at: now) { return }
        Vault.routine = p.rules
        Vault.routinePending = nil
    }

    /// Registers the daily DeviceActivity window when the times changed or nothing is registered.
    private static func ensureScheduled(_ r: RoutineRules) {
        let center = DeviceActivityCenter()
        guard r.on else {
            if center.activities.contains(.routine) { center.stopMonitoring([.routine]) }
            if Vault.routineScheduledKey != nil { Vault.routineScheduledKey = nil }
            return
        }
        if Vault.routineScheduledKey == r.scheduleKey, center.activities.contains(.routine) { return }
        let window = DeviceActivitySchedule(
            intervalStart: DayTime.components(r.startMinute),
            intervalEnd: DayTime.components(r.endMinute),
            repeats: true)
        do {
            try center.startMonitoring(.routine, during: window)
            Vault.routineScheduledKey = r.scheduleKey
        } catch {
            // Left unset, so the next sync tries again.
        }
    }

    /// "Try it now": a one-off window that ends with the trial, so the monitor takes the shield
    /// down then even if the app is closed.
    static func scheduleTrial(until end: Date) {
        let cal = Calendar.current
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let window = DeviceActivitySchedule(
            intervalStart: cal.dateComponents(parts, from: Date()),
            intervalEnd: cal.dateComponents(parts, from: end),
            repeats: false)
        let center = DeviceActivityCenter()
        center.stopMonitoring([.routineTrial])
        try? center.startMonitoring(.routineTrial, during: window)
    }

    /// Until 1.2.0 a second lock kept the phone shut to a fixed time at home, routine done or not.
    /// A phone updating from then still has its shield, windows and rules, and iOS keeps all three
    /// through an update. Runs in the app and the monitor, whichever comes first, until it sticks.
    private static func retireOldLock() {
        guard !Vault.oldLockRetired else { return }
        ManagedSettingsStore(named: .oldLock).clearAllSettings()
        let center = DeviceActivityCenter()
        let windows = [DeviceActivityName.oldLock, .oldRelease].filter { center.activities.contains($0) }
        if !windows.isEmpty { center.stopMonitoring(windows) }
        Vault.forget(["rules", "pending", "place", "progress", "scheduledKey"])
        Vault.oldLockRetired = true
    }
}
