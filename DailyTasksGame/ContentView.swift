//
//  ContentView.swift
//  DailyTasksGame
//
//  Created by cmStudent on 2026/11/16.
//

import Combine
import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(NotificationSettingsStore.enabledKey)
    private var notificationsEnabled = NotificationSettingsStore.defaultEnabled
    @AppStorage(NotificationSettingsStore.leadTimeKey)
    private var leadTimeMinutes = NotificationSettingsStore.defaultLeadTimeMinutes

    @AppStorage(AppearanceSettingsStore.modeKey)
    private var appearanceMode = AppearanceSettingsStore.defaultMode

    var body: some View {
        TabView {
            TodayView()
                .tabItem {
                    Label("今日", systemImage: "list.bullet")
                }

            StatisticsView()
                .tabItem {
                    Label("統計", systemImage: "chart.bar")
                }

            SettingsView()
                .tabItem {
                    Label("設定", systemImage: "gearshape")
                }
        }
        .preferredColorScheme(appearanceMode.colorScheme)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { refreshNotifications() }
        }
        .onDeviceClockChange { WidgetTimelineRefresh.request() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
            .receive(on: DispatchQueue.main)) { _ in
            WidgetTimelineRefresh.request()
        }
        .onChange(of: notificationsEnabled) { refreshNotifications() }
        .onChange(of: leadTimeMinutes) { refreshNotifications() }
    }

    private func refreshNotifications() {
        NotificationRefreshCoordinator.shared.requestRefresh(context: modelContext)
    }
}

#Preview {
    ContentView()
}
