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
    private let store = Result { try ApplicationStore.open() }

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
