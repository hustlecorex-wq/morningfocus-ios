import Foundation
import FamilyControls

/// The morning routine: weight, meditation, skincare, hairstyle, creatine. From the start time every app is
/// shut except the routine apps (Morning Focus and Healthy Minds) until all five are done.
///
/// It is the app's only lock: done means the phone is open. Changes that make it weaker wait 24 hours.
struct RoutineRules: Codable {
    var on = false
    /// Minutes after midnight. The shield goes up here every day.
    var startMinute = 4 * 60
    /// The safety release. If the routine is still not done here, the shield comes down anyway,
    /// so a bug can never keep the phone shut all day. Default 12:00.
    var endMinute = 12 * 60
    /// Apps that open during the routine: Morning Focus, Healthy Minds, anything truly needed.
    var allowed = FamilyActivitySelection()

    var scheduleKey: String { "\(startMinute)-\(endMinute)" }

    /// true when going from `old` to these rules makes the routine easier to get around.
    func loosens(from old: RoutineRules) -> Bool {
        guard old.on else { return false }
        if !on { return true }
        if startMinute > old.startMinute || endMinute < old.endMinute { return true }
        if !allowed.applicationTokens.isSubset(of: old.allowed.applicationTokens) { return true }
        if !allowed.webDomainTokens.isSubset(of: old.allowed.webDomainTokens) { return true }
        return false
    }
}

struct RoutinePending: Codable {
    var rules: RoutineRules
    var effectiveAt: Date
}

enum RoutineStep: Int, Codable, CaseIterable, Identifiable {
    case weight, meditation, skincare, hairstyle, creatine

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .weight: return "Weight"
        case .meditation: return "Meditation"
        case .skincare: return "Skincare"
        case .hairstyle: return "Hairstyle"
        case .creatine: return "Creatine"
        }
    }
}

/// One morning's progress, keyed by the calendar day.
struct RoutineDay: Codable {
    var day: String
    var weightKg: Double?
    var weightAt: Date?
    /// When Morning Focus last sent him to Healthy Minds.
    var meditationOpenedAt: Date?
    var meditationAt: Date?
    var meditationMinutes: Int?
    /// How many of the three skincare products are on.
    var skincare = 0
    var skincareAt: Date?
    var hairstyleAt: Date?
    var creatineAt: Date?
    /// "Try it now": a run started by hand outside the window. It holds until this time at most.
    var trialUntil: Date?

    init(day: String) { self.day = day }

    var done: Bool { creatineAt != nil }

    func isDone(_ step: RoutineStep) -> Bool {
        switch step {
        case .weight: return weightAt != nil
        case .meditation: return meditationAt != nil
        case .skincare: return skincareAt != nil
        case .hairstyle: return hairstyleAt != nil
        case .creatine: return creatineAt != nil
        }
    }

    /// The first step not done yet. The steps run strictly in order.
    var current: RoutineStep? { RoutineStep.allCases.first { !isDone($0) } }

    var doneCount: Int { RoutineStep.allCases.filter { isDone($0) }.count }
}

struct RoutineLog: Codable {
    var streak = 0
    var best = 0
    var lastDay: String?
}

/// Morning order: clean skin first, moisturizer on clean skin, sunscreen last so nothing dilutes
/// or rubs it off (American Academy of Dermatology order for the morning).
enum Skincare {
    static let products: [(name: String, how: String)] = [
        ("Cleanser", "Wash your face, rinse with lukewarm water, pat dry."),
        ("Moisturizer", "A thin layer on face and neck."),
        ("UV cream", "Always last. Two finger lengths for face and neck."),
    ]
}

enum Routine {
    static let healthyMindsBundle = "com.healthymindsinnovations.healthyminds"
    /// How long "Try it now" can hold the phone at most.
    static let trialLength: TimeInterval = 60 * 60

    static func inWindow(_ r: RoutineRules, at now: Date) -> Bool {
        let m = DayTime.minuteOfDay(now)
        return m >= r.startMinute && m < r.endMinute
    }

    /// Today's progress: the stored day if it is today, else a fresh one.
    static func today(at now: Date) -> RoutineDay {
        let key = DayTime.dayKey(now)
        if let d = Vault.routineDay, d.day == key { return d }
        return RoutineDay(day: key)
    }

    /// The routine holds the phone right now.
    static func isActive(_ r: RoutineRules?, _ d: RoutineDay, at now: Date) -> Bool {
        guard let r, r.on, !d.done else { return false }
        if let t = d.trialUntil, now < t { return true }
        return inWindow(r, at: now)
    }

    /// When an unfinished routine lets go today: the safety release, or the end of a trial.
    static func releaseAt(_ r: RoutineRules?, _ d: RoutineDay, at now: Date) -> Date? {
        guard let r, r.on else { return nil }
        var ends: [Date] = []
        if inWindow(r, at: now) { ends.append(DayTime.date(r.endMinute, on: now)) }
        if let t = d.trialUntil, now < t { ends.append(t) }
        return ends.max()
    }

    /// The same check from stored state, for the extensions and the Shortcuts action.
    static func activeNow(at now: Date = Date()) -> Bool {
        isActive(Vault.routine, today(at: now), at: now)
    }
}
