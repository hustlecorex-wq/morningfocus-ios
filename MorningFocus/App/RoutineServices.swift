import AppIntents
import Foundation
import HealthKit
import UIKit
import UserNotifications

// MARK: - Healthy Minds

/// Opens Healthy Minds. It publishes no documented link, so the likely URL schemes are tried in
/// turn and the one that works is remembered. Opening an unknown scheme fails quietly.
enum HealthyMinds {
    static let schemes = [
        "com.healthymindsinnovations.healthyminds",
        "healthyminds",
        "healthymindsprogram",
        "healthymindsinnovations",
        "hminnovations",
        "humin",
    ]

    @MainActor
    static func open() async -> Bool {
        var order = schemes
        if let known = Vault.healthyMindsScheme {
            order.removeAll { $0 == known }
            order.insert(known, at: 0)
        }
        for scheme in order {
            guard let url = URL(string: scheme + "://") else { continue }
            if await UIApplication.shared.open(url) {
                if Vault.healthyMindsScheme != scheme { Vault.healthyMindsScheme = scheme }
                return true
            }
        }
        return false
    }
}

// MARK: - Apple Health

/// Healthy Minds logs every session as Mindful Minutes in Apple Health. A session that ended
/// after the meditation step began ticks the step by itself.
enum Mindful {
    private static let store = HKHealthStore()
    private static let type = HKCategoryType(.mindfulSession)

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    static func requestAccess() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [], read: [type])
        Vault.healthAsked = true
    }

    /// Minutes of the newest mindful session at least a minute long that ended after `since`.
    static func sessionMinutes(since: Date) async -> Int? {
        guard available else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: since.addingTimeInterval(-3 * 3600), end: nil, options: [])
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 20)
        guard let samples = try? await query.result(for: store) else { return nil }
        for s in samples {
            let length = s.endDate.timeIntervalSince(s.startDate)
            if s.endDate >= since && length >= 60 {
                return max(1, Int((length / 60).rounded()))
            }
        }
        return nil
    }
}

// MARK: - Weight to the Workout app

/// The morning weight goes to the same dashboard route HCX Workout uses (PUT one row per day),
/// and Workout pulls it on its next launch. No key: the route takes the dashboard's admin marker,
/// the same thing the Workout app sends.
enum WeightSync {
    private static let base = "https://app.hustlecorex.com"

    /// Queues the weight, then tries to send everything waiting.
    static func save(day: String, kg: Double) async {
        var box = Vault.weightOutbox
        box[day] = kg
        Vault.weightOutbox = box
        Vault.lastWeight = kg
        await flush()
    }

    /// Sends the queued weights. Anything that fails stays queued for the next app open.
    static func flush() async {
        let box = Vault.weightOutbox
        guard !box.isEmpty, let url = URL(string: base + "/api/health/weight-day?role=admin") else { return }
        var left = box
        for (day, kg) in box {
            var req = URLRequest(url: url)
            req.httpMethod = "PUT"
            req.timeoutInterval = 15
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["date": day, "weight": kg, "source": "phone"])
            if let answer = try? await URLSession.shared.data(for: req),
               let http = answer.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                left[day] = nil
            }
        }
        Vault.weightOutbox = left
    }

    /// The newest weight on the dashboard, for the hint in the field.
    static func refreshLast() async {
        let since = DayTime.dayKey(Date().addingTimeInterval(-45 * 86400))
        guard let url = URL(string: base + "/api/health/weight?since=\(since)&role=admin") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        guard let answer = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: answer.0) as? [String: Any],
              let entries = json["entries"] as? [[String: Any]] else { return }
        var best: (day: String, kg: Double)?
        for e in entries {
            guard let day = e["date"] as? String, let kg = (e["weight"] as? NSNumber)?.doubleValue else { continue }
            if best == nil || day > best!.day { best = (day, kg) }
        }
        if let best { Vault.lastWeight = best.kg }
    }
}

// MARK: - Lock screen note

/// A quiet note on the Lock Screen at the start time. Tapping it opens the routine. Passive: no
/// sound or buzz at 04:00.
enum RoutineNotice {
    static let id = "routine.start"

    static func request() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func allowed() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    static func schedule(_ r: RoutineRules?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let r, r.on else { return }
        let content = UNMutableNotificationContent()
        content.title = "Good morning"
        content.body = "Your routine is waiting: weight, meditation, skincare, hairstyle, creatine."
        content.interruptionLevel = .passive
        let trigger = UNCalendarNotificationTrigger(dateMatching: DayTime.components(r.startMinute), repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func clearDelivered() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}

// MARK: - Come back

/// iOS never lets an app pull itself back to the front, and the Home Screen cannot be covered.
/// So when he leaves Morning Focus while the routine holds the phone, a note comes at once and
/// again every minute. Tapping it opens the routine. All of them go the moment he is back.
enum ComeBack {
    static let prefix = "routine.back."
    static let count = 20

    static func schedule(day: RoutineDay, until end: Date?) {
        cancel()
        guard let step = day.current else { return }
        // In Healthy Minds he is meant to be away, so the first one waits out a long session.
        let first: TimeInterval = step == .meditation ? 25 * 60 : 2
        let now = Date()
        let center = UNUserNotificationCenter.current()
        for i in 0..<count {
            let after = first + Double(i) * 60
            if let end, now.addingTimeInterval(after) >= end { break }
            let content = UNMutableNotificationContent()
            content.title = "Morning routine first"
            content.body = "\(day.doneCount) of \(RoutineStep.allCases.count) done. Next: \(step.title.lowercased()). Tap to go back."
            content.interruptionLevel = .active
            content.threadIdentifier = "routine.back"
            content.relevanceScore = 1
            center.add(UNNotificationRequest(
                identifier: prefix + String(i), content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: after, repeats: false)))
        }
    }

    static func cancel() {
        let ids = (0..<count).map { prefix + String($0) }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}

// MARK: - Shortcuts

/// For a Shortcuts automation ("When my alarm is stopped, run Start morning routine"): the moment
/// he stops the alarm, Morning Focus comes up on the routine. It starts in the background and only
/// comes forward while the routine is not done, so on a finished morning it does nothing.
struct StartMorningRoutine: AppIntent {
    static let title: LocalizedStringResource = "Start morning routine"
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    func perform() async throws -> some IntentResult {
        guard Routine.activeNow() else { return .result() }
        if systemContext.currentMode.canContinueInForeground {
            try? await continueInForeground(alwaysConfirm: false)
        }
        return .result()
    }
}

struct MorningShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartMorningRoutine(),
            phrases: ["Start my morning in \(.applicationName)"],
            shortTitle: "Morning routine",
            systemImageName: "sunrise")
    }
}
