import Foundation

@MainActor
struct NotificationSettingsStore {
    static let enabledKey = "notifications.enabled"
    static let leadTimeKey = "notifications.lead-time-minutes"
    static let defaultEnabled = false
    static let defaultLeadTimeMinutes = 60

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? Self.defaultEnabled }
        nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var leadTimeMinutes: Int {
        get { defaults.object(forKey: Self.leadTimeKey) as? Int ?? Self.defaultLeadTimeMinutes }
        nonmutating set { defaults.set(newValue, forKey: Self.leadTimeKey) }
    }
}
