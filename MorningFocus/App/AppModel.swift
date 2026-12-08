import SwiftUI
import UIKit
import Combine
import CoreLocation
import FamilyControls

/// What the screens show, read from the Vault, plus every action the screens can take.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum SaveOutcome {
        case applied
        case delayed(Date)
        case locked
    }

    /// Weaker changes wait this long. Stricter ones start at once.
    static let coolDown: TimeInterval = 24 * 3600

    @Published private(set) var rules: FocusRules?
    @Published private(set) var pending: PendingChange?
    @Published private(set) var progress = Progress()
    @Published private(set) var place: Place = .unknown
    @Published private(set) var placeAt: Date?
    @Published private(set) var screenTime: AuthorizationStatus = .notDetermined
    @Published private(set) var location: CLAuthorizationStatus = .notDetermined
    @Published private(set) var selfShieldedAt: Date?
    @Published private(set) var now = Date()

    // Morning routine
    @Published private(set) var routine: RoutineRules?
    @Published private(set) var routinePending: RoutinePending?
    @Published private(set) var today = RoutineDay(day: "")
    @Published private(set) var routineLog = RoutineLog()
    @Published private(set) var lastWeight: Double?
    @Published private(set) var healthyMindsShieldedAt: Date?
    /// Healthy Minds could not be opened by link: he opens it from the Home Screen.
    @Published private(set) var healthyMindsUnreachable = false
    /// The Apple Health check is running (shown as a quiet line on the meditation step).
    @Published private(set) var checkingHealth = false
    /// The last step was just ticked: the green screen stays until he leaves the app.
    @Published var justFinished = false
    @Published private(set) var notificationsOn = false

    /// CI screenshots only: `-mfDemo weight|meditation|skincare|hairstyle|creatine|done|home`. Never set on a phone.
    static let demo: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-mfDemo"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()

    private var ticker: Timer?
    private var bag = Set<AnyCancellable>()
    private var lastBlocking = false
    private var lastRoutine = false

    init() {
        screenTime = AuthorizationCenter.shared.authorizationStatus
        AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in if Self.demo == nil { self?.screenTime = status } }
            .store(in: &bag)
        LocationService.shared.onChange = { [weak self] in self?.reload() }
        reload()
        if let d = Self.demo { loadDemo(d) }
        lastBlocking = blocking
        lastRoutine = routineActive
        ticker = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: - Derived

    var armed: Bool { rules?.armed == true }

    /// The shield is (or should be) up right now.
    var blocking: Bool {
        guard let r = rules, r.armed, Enforcer.inWindow(r, at: now) else { return false }
        guard r.homeOnly, r.home != nil else { return true }
        return place != .away
    }

    /// The routine holds the phone: the routine screen covers everything.
    var routineActive: Bool {
        if Self.demo != nil { return demoRoutine }
        return Routine.isActive(routine, today, at: now)
    }

    var routineOn: Bool { routine?.on == true }

    /// "Try it now" is offered: the routine is on, today's is not done, and it is not running.
    var canTry: Bool { routineOn && !today.done && !routineActive }

    /// Inside the window but not locked, because the phone is away from home.
    var pausedAway: Bool {
        guard let r = rules, r.armed, Enforcer.inWindow(r, at: now) else { return false }
        return !blocking
    }

    // MARK: - Refresh

    func reload() {
        now = Date()
        rules = Vault.rules
        pending = Vault.pending
        progress = Vault.progress
        place = Enforcer.place(at: now)
        placeAt = Vault.place?.at
        location = LocationService.shared.authorization
        selfShieldedAt = Vault.selfShieldedAt
        guard Self.demo == nil else { return }
        routine = Vault.routine
        routinePending = Vault.routinePending
        today = Routine.today(at: now)
        routineLog = Vault.routineLog
        lastWeight = Vault.lastWeight
        healthyMindsShieldedAt = Vault.healthyMindsShieldedAt
    }

    /// App opened or brought back: re-apply, re-read, ask for a fresh location fix.
    func refresh(checkLocation: Bool) {
        guard Self.demo == nil else { return }
        ComeBack.cancel()
        Enforcer.sync()
        LocationService.shared.refreshMonitoring()
        reload()
        lastBlocking = blocking
        lastRoutine = routineActive
        RoutineNotice.schedule(routine)
        Task { @MainActor [weak self] in
            await WeightSync.flush()
            if self?.routineActive == true, self?.today.weightAt == nil {
                await WeightSync.refreshLast()
                self?.lastWeight = Vault.lastWeight
            }
            self?.notificationsOn = await RoutineNotice.allowed()
            await self?.checkMeditation()
        }
        if checkLocation { LocationService.shared.requestFix() }
        // The Screen Time status can read "not determined" for a moment after launch. Judge it
        // a few seconds later so a cold start is never logged as switching it off.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self?.checkScreenTime()
        }
    }

    private func tick() {
        guard Self.demo == nil else { return }
        reload()
        let b = blocking
        let r = routineActive
        if b != lastBlocking || r != lastRoutine {
            // A boundary passed while the app was open; the extension does the same, this is the
            // belt to its braces.
            Enforcer.sync()
            lastBlocking = b
            lastRoutine = r
        }
        // Also when Healthy Minds was opened from the Home Screen instead of the button.
        if r, today.current == .meditation {
            Task { @MainActor [weak self] in await self?.checkMeditation() }
        }
    }

    /// Screen Time access switched off while armed is the one way around the lock iOS leaves
    /// open. It cannot be stopped, so it is recorded: the streak resets and the app says so.
    private func checkScreenTime() {
        let status = AuthorizationCenter.shared.authorizationStatus
        screenTime = status
        var p = Vault.progress
        if armed && status != .approved {
            if p.offSince == nil {
                p.offSince = Date()
                p.breaches.append(Date())
                p.streak = 0
                Vault.progress = p
            }
        } else if status == .approved, p.offSince != nil {
            p.offSince = nil
            Vault.progress = p
        }
        progress = p
    }

    // MARK: - Actions

    func requestScreenTime() {
        Task { @MainActor in
            try? await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            self.screenTime = AuthorizationCenter.shared.authorizationStatus
            self.refresh(checkLocation: false)
        }
    }

    func requestLocation() {
        switch LocationService.shared.authorization {
        case .notDetermined:
            LocationService.shared.requestWhenInUse()
        case .authorizedWhenInUse:
            LocationService.shared.requestAlways()
        default:
            openSettings()
        }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    func checkLocationNow() {
        LocationService.shared.requestFix { [weak self] _ in self?.reload() }
    }

    /// First start. Everything before this applies at once.
    func arm(_ draft: FocusRules) {
        var r = draft
        r.armed = true
        Vault.rules = r
        Vault.pending = nil
        Vault.selfShieldedAt = nil
        LocationService.shared.refreshMonitoring()
        Enforcer.sync()
        reload()
        lastBlocking = blocking
        LocationService.shared.requestFix()
    }

    /// Saves edited rules. Locked during the morning; weaker changes wait 24 hours.
    func save(_ draft: FocusRules) -> SaveOutcome {
        let current = Vault.rules
        if let cur = current, Enforcer.shouldBlock(cur, at: Date()) { return .locked }
        if let cur = current, draft.loosens(from: cur) {
            let at = Date().addingTimeInterval(Self.coolDown)
            Vault.pending = PendingChange(rules: draft, effectiveAt: at)
            reload()
            return .delayed(at)
        }
        Vault.rules = draft
        // A new save replaces any change still waiting.
        Vault.pending = nil
        Vault.selfShieldedAt = nil
        LocationService.shared.refreshMonitoring()
        Enforcer.sync()
        reload()
        lastBlocking = blocking
        return .applied
    }

    func cancelPending() {
        Vault.pending = nil
        reload()
    }

    func dismissSelfShieldWarning() {
        Vault.selfShieldedAt = nil
        reload()
    }

    // MARK: - Morning routine

    /// Writes today's progress and re-judges the shield.
    private func store(_ d: RoutineDay) {
        guard Self.demo == nil else { today = d; return }
        Vault.routineDay = d
        today = d
    }

    /// Step 1. The weight goes to the dashboard for HCX Workout, then Healthy Minds opens.
    func saveWeight(_ kg: Double) {
        var d = demoOrToday()
        guard d.current == .weight else { return }
        d.weightKg = (kg * 10).rounded() / 10
        d.weightAt = Date()
        store(d)
        lastWeight = d.weightKg
        if Self.demo == nil {
            let day = d.day
            let saved = d.weightKg ?? kg
            Task { await WeightSync.save(day: day, kg: saved) }
        }
        // A beat to see the tick turn green, then straight into the meditation.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            await self?.openHealthyMinds()
        }
    }

    /// Step 2. Opens Healthy Minds and remembers when, so a session ending after it counts.
    func openHealthyMinds() async {
        var d = demoOrToday()
        guard d.current == .meditation else { return }
        d.meditationOpenedAt = Date()
        store(d)
        guard Self.demo == nil else { return }
        let opened = await HealthyMinds.open()
        healthyMindsUnreachable = !opened
    }

    /// Looks in Apple Health for a finished session since the meditation step began.
    func checkMeditation() async {
        guard Self.demo == nil, routineActive else { return }
        let d = Routine.today(at: Date())
        guard d.current == .meditation, let since = d.weightAt, !checkingHealth else { return }
        checkingHealth = true
        let minutes = await Mindful.sessionMinutes(since: since)
        checkingHealth = false
        guard let minutes else { return }
        var fresh = Routine.today(at: Date())
        guard fresh.current == .meditation else { return }
        fresh.meditationAt = Date()
        fresh.meditationMinutes = minutes
        store(fresh)
    }

    /// Ticks the meditation by hand, for when Apple Health never gets the session. Always there.
    func markMeditationDone() {
        var d = demoOrToday()
        guard d.current == .meditation else { return }
        d.meditationAt = Date()
        store(d)
    }

    /// Step 3. The products go on strictly in order.
    func tickSkincare(_ index: Int) {
        var d = demoOrToday()
        guard d.current == .skincare, index == d.skincare else { return }
        d.skincare += 1
        if d.skincare >= Skincare.products.count { d.skincareAt = Date() }
        store(d)
    }

    /// Step 4. One tap, once the skincare is on.
    func takeHairstyle() {
        var d = demoOrToday()
        guard d.current == .hairstyle else { return }
        d.hairstyleAt = Date()
        store(d)
    }

    /// Step 5, the last one. The shield comes down and the screen turns green.
    func takeCreatine() {
        var d = demoOrToday()
        guard d.current == .creatine else { return }
        d.creatineAt = Date()
        d.trialUntil = nil
        store(d)
        justFinished = true
        guard Self.demo == nil else { demoRoutine = false; return }
        var log = Vault.routineLog
        let yesterday = DayTime.dayKey(Date().addingTimeInterval(-86400))
        if log.lastDay != d.day {
            log.streak = log.lastDay == yesterday ? log.streak + 1 : 1
            log.best = max(log.best, log.streak)
            log.lastDay = d.day
            Vault.routineLog = log
        }
        Enforcer.sync()
        RoutineNotice.clearDelivered()
        ComeBack.cancel()
        reload()
        lastRoutine = routineActive
    }

    /// Mornings done in a row, as of today (a missed yesterday shows 0).
    var routineStreak: Int {
        guard let last = routineLog.lastDay else { return 0 }
        let todayKey = DayTime.dayKey(now)
        let yesterday = DayTime.dayKey(now.addingTimeInterval(-86400))
        return last == todayKey || last == yesterday ? routineLog.streak : 0
    }

    /// "Try it now": the real routine, outside the window, at most an hour.
    func startTrial() {
        guard canTry else { return }
        var d = Routine.today(at: Date())
        let until = Date().addingTimeInterval(Routine.trialLength)
        d.trialUntil = until
        store(d)
        Enforcer.scheduleTrial(until: until)
        Enforcer.sync()
        reload()
        lastRoutine = routineActive
    }

    func leftApp() {
        justFinished = false
        guard Self.demo == nil else { return }
        // Left in the middle of the routine: the come-back notes start.
        let at = Date()
        let r = Vault.routine
        let d = Routine.today(at: at)
        guard Routine.isActive(r, d, at: at) else { return }
        ComeBack.schedule(day: d, until: Routine.releaseAt(r, d, at: at))
    }

    enum RoutineSave { case applied, delayed(Date) }

    /// Saves the routine. Weaker changes wait 24 hours, like the lock's rules.
    func saveRoutine(_ draft: RoutineRules) -> RoutineSave {
        if let cur = Vault.routine, draft.loosens(from: cur) {
            let at = Date().addingTimeInterval(Self.coolDown)
            Vault.routinePending = RoutinePending(rules: draft, effectiveAt: at)
            reload()
            return .delayed(at)
        }
        Vault.routine = draft
        Vault.routinePending = nil
        Vault.healthyMindsShieldedAt = nil
        Enforcer.sync()
        RoutineNotice.schedule(draft)
        reload()
        lastRoutine = routineActive
        return .applied
    }

    func cancelRoutinePending() {
        Vault.routinePending = nil
        reload()
    }

    func requestHealth() async {
        await Mindful.requestAccess()
    }

    func requestNotifications() async {
        _ = await RoutineNotice.request()
        notificationsOn = await RoutineNotice.allowed()
        RoutineNotice.schedule(routine)
    }

    func refreshNotificationState() async {
        guard Self.demo == nil else { return }
        notificationsOn = await RoutineNotice.allowed()
    }

    func dismissHealthyMindsWarning() {
        Vault.healthyMindsShieldedAt = nil
        reload()
    }

    // MARK: - Demo (CI screenshots)

    private var demoRoutine = false

    private func demoOrToday() -> RoutineDay {
        Self.demo == nil ? Routine.today(at: Date()) : today
    }

    private func loadDemo(_ step: String) {
        var d = RoutineDay(day: DayTime.dayKey(Date()))
        let t = Date()
        var r = RoutineRules()
        r.on = true
        // "card": the routine not set up yet, as he first sees it. "editor": its setup sheet.
        routine = step == "card" || step == "editor" ? nil : r
        lastWeight = 73.8
        routineLog = RoutineLog(streak: 6, best: 9, lastDay: DayTime.dayKey(t.addingTimeInterval(-86400)))
        demoRoutine = !["home", "card", "editor"].contains(step)
        if ["meditation", "skincare", "hairstyle", "creatine", "done"].contains(step) { d.weightKg = 73.6; d.weightAt = t }
        if step == "meditation" { d.meditationOpenedAt = t }
        if ["skincare", "hairstyle", "creatine", "done"].contains(step) { d.meditationAt = t; d.meditationMinutes = 12 }
        if step == "skincare" { d.skincare = 1 }
        if ["hairstyle", "creatine", "done"].contains(step) { d.skincare = 3; d.skincareAt = t }
        if ["creatine", "done"].contains(step) { d.hairstyleAt = t }
        if step == "done" { d.creatineAt = t; justFinished = true; demoRoutine = false }
        today = d
        screenTime = .approved
        notificationsOn = true
    }
}
