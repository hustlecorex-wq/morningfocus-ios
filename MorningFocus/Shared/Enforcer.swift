import Foundation
import ManagedSettings
import DeviceActivity
import FamilyControls

extension ManagedSettingsStore.Name {
    static let morningFocus = Self("morningFocus")
    /// The morning routine's own shield. Separate from the lock, so finishing the routine takes
    /// down only its shield and the morning lock (if armed) keeps running.
    static let routine = Self("morningRoutine")
}

extension DeviceActivityName {
    /// The lock window itself, e.g. 04:00 to 10:00 every day.
    static let focus = Self("morningFocus")
    /// A second window right after the lock ends. Its start takes the shield down again, so a
    /// missed or early end callback can never leave the phone locked past the end time.
    static let release = Self("morningRelease")
    /// The routine window, e.g. 04:00 to 12:00 every day. Its start puts the routine shield up,
    /// its end is the safety release.
    static let routine = Self("routine")
    /// A one-off window for "Try it now", so the shield comes down at the trial's end even with
    /// the app closed.
    static let routineTrial = Self("routineTrial")
}

/// The one place that decides whether the phone is locked right now, and makes it so.
/// Called by the app (launch, foreground, every location event) and by the monitor extension
/// (window start and end). Same inputs, same answer, wherever it runs.
enum Enforcer {
    /// How long a confirmed "away" is trusted without a new location fix. Older than this, the
    /// app no longer knows where the phone is and the lock fails closed.
    static let awayTrust: TimeInterval = 6 * 3600

    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .morningFocus) }

    static func inWindow(_ r: FocusRules, at now: Date) -> Bool {
        let m = DayTime.minuteOfDay(now)
        return r.days.contains(DayTime.weekday(now)) && m >= r.startMinute && m < r.endMinute
    }

    static func place(at now: Date) -> Place {
        guard let fix = Vault.place else { return .unknown }
        switch fix.place {
        case .home: return .home
        case .away: return now.timeIntervalSince(fix.at) < awayTrust ? .away : .unknown
        case .unknown: return .unknown
        }
    }

    /// Locked when armed, inside the window, and not confirmed away from home. Unknown location
    /// counts as home: switching location off must not be a way out.
    static func shouldBlock(_ r: FocusRules, at now: Date, assumeWindow: Bool = false) -> Bool {
        guard r.armed else { return false }
        if assumeWindow {
            // The window-start callback can land a moment early; judge the day a minute later.
            guard r.days.contains(DayTime.weekday(now.addingTimeInterval(120))) else { return false }
        } else {
            guard inWindow(r, at: now) else { return false }
        }
        guard r.homeOnly, r.home != nil else { return true }
        return place(at: now) != .away
    }

    /// Puts both shields up or takes them down to match the rules. Returns whether the morning
    /// lock is up. `routineEdge`: called at the routine window's start or end, which can land a
    /// moment early, so the routine is judged two minutes later.
    @discardableResult
    static func sync(at now: Date = Date(), assumeWindow: Bool = false, routineEdge: Bool = false) -> Bool {
        let locked = syncLock(at: now, assumeWindow: assumeWindow)
        syncRoutine(at: routineEdge ? now.addingTimeInterval(120) : now)
        return locked
    }

    private static func syncLock(at now: Date, assumeWindow: Bool) -> Bool {
        promotePendingIfDue(at: now)
        switch Vault.read("rules", as: FocusRules.self) {
        case .locked:
            // Restarted overnight and not unlocked yet: the rules cannot be read. At the window
            // start, fail closed. The app re-applies the real rules on the next location event.
            if assumeWindow { applyLockdown(at: now); return true }
            return false
        case .missing:
            clear()
            return false
        case .value(let r):
            ensureScheduled(r)
            if shouldBlock(r, at: now, assumeWindow: assumeWindow) {
                apply(r, at: now)
                return true
            }
            clear()
            return false
        }
    }

    /// Window end. Takes the shield down and counts the morning if it was kept.
    static func endOfWindow(at now: Date) {
        guard !sync(at: now) else { return }
        var p = Vault.progress
        let day = DayTime.dayKey(now)
        if p.blockedDay == day, p.countedDay != day, p.offSince == nil {
            p.streak += 1
            p.best = max(p.best, p.streak)
            p.countedDay = day
            Vault.progress = p
        }
    }

    static func apply(_ r: FocusRules, at now: Date) {
        let s = store
        // The routine apps (Healthy Minds above all) must open under the lock too, or the
        // meditation step could never be done inside the lock window.
        let routine = Vault.routine.flatMap { $0.on ? $0.allowed : nil }
        let apps = r.allowed.applicationTokens.union(routine?.applicationTokens ?? [])
        let sites = r.allowed.webDomainTokens.union(routine?.webDomainTokens ?? [])
        s.shield.applicationCategories = .all(except: apps)
        s.shield.webDomainCategories = .all(except: sites)
        let hide = r.hidden.applicationTokens.subtracting(apps)
        s.application.blockedApplications = hide.isEmpty ? nil : Set(hide.map { Application(token: $0) })
        // No deleting apps (Morning Focus included) and no moving the clock past the end time.
        s.application.denyAppRemoval = true
        s.dateAndTime.requireAutomaticDateAndTime = true
        markBlocked(at: now)
    }

    /// Everything shielded, nothing allowed. Only used when the rules cannot be read.
    static func applyLockdown(at now: Date) {
        let s = store
        s.shield.applicationCategories = .all(except: [])
        s.shield.webDomainCategories = .all(except: [])
        s.application.denyAppRemoval = true
        s.dateAndTime.requireAutomaticDateAndTime = true
    }

    static func clear() {
        store.clearAllSettings()
    }

    private static func markBlocked(at now: Date) {
        var p = Vault.progress
        let day = DayTime.dayKey(now)
        if p.blockedDay != day {
            p.blockedDay = day
            Vault.progress = p
        }
    }

    /// A weaker change becomes the rules once its 24 hours are up, but never in the middle of a
    /// locked morning.
    static func promotePendingIfDue(at now: Date) {
        guard let p = Vault.pending, p.effectiveAt <= now else { return }
        if let current = Vault.rules, shouldBlock(current, at: now) { return }
        Vault.rules = p.rules
        Vault.pending = nil
    }

    /// Registers the daily DeviceActivity windows when the times changed or nothing is registered.
    static func ensureScheduled(_ r: FocusRules) {
        let center = DeviceActivityCenter()
        guard r.armed else {
            // Only the lock's own windows: the routine keeps its schedule.
            if center.activities.contains(.focus) || center.activities.contains(.release) {
                center.stopMonitoring([.focus, .release])
            }
            if Vault.scheduledKey != nil { Vault.scheduledKey = nil }
            return
        }
        if Vault.scheduledKey == r.scheduleKey, center.activities.contains(.focus) { return }
        let focus = DeviceActivitySchedule(
            intervalStart: DayTime.components(r.startMinute),
            intervalEnd: DayTime.components(r.endMinute),
            repeats: true)
        let release = DeviceActivitySchedule(
            intervalStart: DayTime.components(r.endMinute),
            intervalEnd: DayTime.components(min(r.endMinute + 20, 23 * 60 + 59)),
            repeats: true)
        do {
            try center.startMonitoring(.focus, during: focus)
            try center.startMonitoring(.release, during: release)
            Vault.scheduledKey = r.scheduleKey
        } catch {
            // Left unset, so the next sync tries again.
        }
    }

    // MARK: - Morning routine

    static var routineStore: ManagedSettingsStore { ManagedSettingsStore(named: .routine) }

    /// Routine shield up while the routine runs and is not done, down otherwise. Returns whether
    /// it is up.
    @discardableResult
    static func syncRoutine(at now: Date = Date()) -> Bool {
        promoteRoutinePendingIfDue(at: now)
        switch Vault.read("routine", as: RoutineRules.self) {
        case .locked:
            // Restarted and not unlocked since: nothing can be read. Leave the shield as it is,
            // the app puts it right the moment it opens.
            return false
        case .missing:
            routineStore.clearAllSettings()
            return false
        case .value(let r):
            ensureRoutineScheduled(r)
            if Routine.isActive(r, Routine.today(at: now), at: now) {
                applyRoutine(r)
                return true
            }
            routineStore.clearAllSettings()
            return false
        }
    }

    static func applyRoutine(_ r: RoutineRules) {
        let s = routineStore
        s.shield.applicationCategories = .all(except: r.allowed.applicationTokens)
        s.shield.webDomainCategories = .all(except: r.allowed.webDomainTokens)
        s.application.denyAppRemoval = true
        s.dateAndTime.requireAutomaticDateAndTime = true
    }

    /// A weaker routine change becomes the rules once its 24 hours are up, but never while the
    /// routine holds the phone.
    static func promoteRoutinePendingIfDue(at now: Date) {
        guard let p = Vault.routinePending, p.effectiveAt <= now else { return }
        if Routine.isActive(Vault.routine, Routine.today(at: now), at: now) { return }
        Vault.routine = p.rules
        Vault.routinePending = nil
    }

    static func ensureRoutineScheduled(_ r: RoutineRules) {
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
}
