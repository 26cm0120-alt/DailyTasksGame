import Foundation
import SwiftUI
import Testing
@testable import DailyTasksGame

struct AppearanceSettingsStoreTests {
    @Test func savesAndReadsAppearanceMode() throws {
        let suite = "AppearanceSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppearanceSettingsStore(defaults: defaults)
        #expect(store.mode == .automatic)

        for mode in AppearanceMode.allCases {
            store.mode = mode
            let reopenedDefaults = try #require(UserDefaults(suiteName: suite))
            let reopened = AppearanceSettingsStore(defaults: reopenedDefaults)
            #expect(reopened.mode == mode)
        }

        defaults.set("unknown", forKey: AppearanceSettingsStore.modeKey)
        #expect(store.mode == .automatic)
    }

    @Test func storedModesMapToPreferredColorSchemes() throws {
        let suite = "AppearanceSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppearanceSettingsStore(defaults: defaults)
        let cases: [(String, ColorScheme?)] = [("automatic", nil), ("light", .light), ("dark", .dark)]

        for (value, expectedScheme) in cases {
            defaults.set(value, forKey: AppearanceSettingsStore.modeKey)
            #expect(store.mode.colorScheme == expectedScheme)
        }
    }
}
