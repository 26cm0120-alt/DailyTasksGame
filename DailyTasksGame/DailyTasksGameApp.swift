//
//  DailyTasksGameApp.swift
//  DailyTasksGame
//
//  Created by cmStudent on 2026/11/16.
//

import SwiftUI
import SwiftData

@main
struct DailyTasksGameApp: App {
    private let store = Result {
        #if DEBUG
        // UIテストでは実データに触れず、起動エラーの表示を確認する。
        if ProcessInfo.processInfo.arguments.contains("--ui-test-store-open-error") {
            throw PublishedStore.StoreError.publishedStoreMissing
        }
        #endif
        return try ApplicationStore.open()
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case let .success(container):
                ContentView()
                    .modelContainer(container)
            case let .failure(error):
                ContentUnavailableView {
                    Label("データを開けませんでした", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error.localizedDescription)
                }
            }
        }
    }
}
