import Foundation
import FamilyControls

struct Home: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    /// Meters. Everything inside this circle counts as home.
    var radius: Double
}

/// What the morning lock does. Changes that make it weaker wait 24 hours (see AppModel.save).
struct FocusRules: Codable {
    var armed = false
    /// Minutes after midnight. Default 04:00 to 10:00.
    var startMinute = 4 * 60
    var endMinute = 10 * 60
    /// Calendar weekdays: 1 = Sunday ... 7 = Saturday.
    var days: Set<Int> = Set(1...7)
    /// true: the lock only runs at home. false: it runs wherever the phone is.
    var homeOnly = true
    var home: Home?
    /// Apps and websites that stay usable. Everything else is covered by the shield.
    var allowed = FamilyActivitySelection()
    /// Apps taken off the Home Screen during the lock (single apps only, categories are ignored).
    var hidden = FamilyActivitySelection()

    var scheduleKey: String { "\(startMinute)-\(endMinute)" }

    /// true when going from `old` to these rules gives the morning less protection.
    func loosens(from old: FocusRules) -> Bool {
        guard old.armed else { return false }
        if !armed { return true }
        if startMinute > old.startMinute || endMinute < old.endMinute { return true }
        if !old.days.isSubset(of: days) { return true }
        if homeOnly && !old.homeOnly { return true }
        if homeOnly, let h = home {
            guard let o = old.home else { return true }
            let moved = GeoDistance.between(h, o) > 25
            if moved || h.radius < o.radius { return true }
        }
        if !allowed.applicationTokens.isSubset(of: old.allowed.applicationTokens) { return true }
        if !allowed.webDomainTokens.isSubset(of: old.allowed.webDomainTokens) { return true }
        if !old.hidden.applicationTokens.isSubset(of: hidden.applicationTokens) { return true }
        return false
    }
}

struct PendingChange: Codable {
    var rules: FocusRules
    var effectiveAt: Date
}

enum Place: String, Codable {
    case home, away, unknown
}

struct PlaceFix: Codable {
    var place: Place
    var at: Date
}

struct Progress: Codable {
    /// Mornings in a row the lock ran start to end with Screen Time access on.
    var streak = 0
    var best = 0
    /// The day ("yyyy-MM-dd") the shield last went up.
    var blockedDay: String?
    /// The last day added to the streak.
    var countedDay: String?
    /// When the app found Screen Time access switched off while the lock was armed.
    var offSince: Date?
    var breaches: [Date] = []
}

/// Flat-earth distance, plenty for "did the home pin move more than 25 m".
enum GeoDistance {
    static func between(_ a: Home, _ b: Home) -> Double {
        let dLat = (a.latitude - b.latitude) * 111_320
        let dLon = (a.longitude - b.longitude) * 111_320 * cos(a.latitude * .pi / 180)
        return (dLat * dLat + dLon * dLon).squareRoot()
    }
}

enum DayTime {
    static var calendar: Calendar { Calendar.current }

    static func minuteOfDay(_ d: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func weekday(_ d: Date) -> Int { calendar.component(.weekday, from: d) }

    static func dayKey(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func hhmm(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    static func components(_ minute: Int) -> DateComponents {
        DateComponents(hour: minute / 60, minute: minute % 60)
    }

    static func date(_ minute: Int, on day: Date) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day
    }

    /// The next (or current) lock window: today's if it has not ended yet, else the next active day.
    static func nextWindow(_ r: FocusRules, after now: Date) -> (start: Date, end: Date)? {
        let today = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            guard r.days.contains(weekday(day)) else { continue }
            let start = date(r.startMinute, on: day)
            let end = date(r.endMinute, on: day)
            if end > now { return (start, end) }
        }
        return nil
    }
}
