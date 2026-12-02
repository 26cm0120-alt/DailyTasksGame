import Foundation
import SwiftUI

nonisolated enum AppearanceMode: String, CaseIterable {
    case automatic
    case light
    case dark

    var label: String {
        switch self {
        case .automatic: "自動"
        case .light: "ライト"
        case .dark: "ダーク"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

nonisolated struct AppearanceSettingsStore {
    static let modeKey = "appearance.mode"
    static let defaultMode = AppearanceMode.automatic

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mode: AppearanceMode {
        get { defaults.string(forKey: Self.modeKey).flatMap(AppearanceMode.init(rawValue:)) ?? Self.defaultMode }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.modeKey) }
    }
}
