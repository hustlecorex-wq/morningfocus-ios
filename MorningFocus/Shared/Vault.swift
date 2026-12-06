import Foundation
import Security

/// Storage shared by the app and both extensions. It lives in a keychain group, not an App Group:
/// a keychain group needs no extra capability on the App ID, so signing on the build machine stays
/// one step (same choice as Tick). Every value is a small JSON blob.
///
/// Items are readable after the first unlock since boot. Before that the monitor extension gets
/// `.locked` back and fails closed (see Enforcer.sync).
enum Vault {
    private static let service = "com.mikolas.morningfocus"

    private static var accessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String, !prefix.isEmpty else { return nil }
        return prefix + "com.mikolas.morningfocus.shared"
    }

    private static func query(_ key: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    enum Read<T> {
        case value(T)
        case missing
        case locked
    }

    static func read<T: Decodable>(_ key: String, as type: T.Type) -> Read<T> {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        switch status {
        case errSecSuccess:
            guard let data = out as? Data, let value = try? JSONDecoder().decode(T.self, from: data) else { return .missing }
            return .value(value)
        case errSecItemNotFound:
            return .missing
        default:
            // errSecInteractionNotAllowed: the phone has not been unlocked since it restarted.
            return .locked
        }
    }

    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        if case .value(let v) = read(key, as: type) { return v }
        return nil
    }

    static func save<T: Encodable>(_ key: String, _ value: T?) {
        let q = query(key)
        guard let value, let data = try? JSONEncoder().encode(value) else {
            SecItemDelete(q as CFDictionary)
            return
        }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add.merge(attrs) { _, new in new }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    // MARK: - Typed values

    /// The rules in force. Written by the app; the monitor extension only promotes a due change.
    static var rules: FocusRules? {
        get { load("rules", as: FocusRules.self) }
        set { save("rules", newValue) }
    }

    /// A change that makes the focus weaker, waiting out its 24 hours.
    static var pending: PendingChange? {
        get { load("pending", as: PendingChange.self) }
        set { save("pending", newValue) }
    }

    /// The last thing location said: home, away, or nothing known.
    static var place: PlaceFix? {
        get { load("place", as: PlaceFix.self) }
        set { save("place", newValue) }
    }

    static var progress: Progress {
        get { load("progress", as: Progress.self) ?? Progress() }
        set { save("progress", newValue) }
    }

    /// Set by the shield extension when it had to cover Morning Focus itself.
    static var selfShieldedAt: Date? {
        get { load("selfShieldedAt", as: Date.self) }
        set { save("selfShieldedAt", newValue) }
    }

    /// The start-end pair the DeviceActivity schedule was last registered with.
    static var scheduledKey: String? {
        get { load("scheduledKey", as: String.self) }
        set { save("scheduledKey", newValue) }
    }

    // MARK: - Morning routine

    static var routine: RoutineRules? {
        get { load("routine", as: RoutineRules.self) }
        set { save("routine", newValue) }
    }

    /// A routine change that makes it weaker, waiting out its 24 hours.
    static var routinePending: RoutinePending? {
        get { load("routinePending", as: RoutinePending.self) }
        set { save("routinePending", newValue) }
    }

    static var routineDay: RoutineDay? {
        get { load("routineDay", as: RoutineDay.self) }
        set { save("routineDay", newValue) }
    }

    static var routineLog: RoutineLog {
        get { load("routineLog", as: RoutineLog.self) ?? RoutineLog() }
        set { save("routineLog", newValue) }
    }

    static var routineScheduledKey: String? {
        get { load("routineScheduledKey", as: String.self) }
        set { save("routineScheduledKey", newValue) }
    }

    /// The URL scheme that opened Healthy Minds last time.
    static var healthyMindsScheme: String? {
        get { load("healthyMindsScheme", as: String.self) }
        set { save("healthyMindsScheme", newValue) }
    }

    /// Set by the shield extension when it had to cover Healthy Minds during the routine.
    static var healthyMindsShieldedAt: Date? {
        get { load("healthyMindsShieldedAt", as: Date.self) }
        set { save("healthyMindsShieldedAt", newValue) }
    }

    /// Weights not yet accepted by the dashboard, date -> kg. Sent on the next app open.
    static var weightOutbox: [String: Double] {
        get { load("weightOutbox", as: [String: Double].self) ?? [:] }
        set { save("weightOutbox", newValue.isEmpty ? nil : newValue) }
    }

    /// The newest weight the dashboard knows, shown as the hint in the weight field.
    static var lastWeight: Double? {
        get { load("lastWeight", as: Double.self) }
        set { save("lastWeight", newValue) }
    }

    /// Apple Health access was asked for once (iOS never says whether reading was allowed).
    static var healthAsked: Bool {
        get { load("healthAsked", as: Bool.self) ?? false }
        set { save("healthAsked", newValue) }
    }
}
