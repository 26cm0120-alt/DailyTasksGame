import Foundation
import SwiftData
import Testing
@testable import DailyTasksGame

@MainActor
struct ApplicationStoreTests {
    @Test func migrationRetainsValuesIDsAndRelationships() throws {
        try withStore { store in
            let source = try seed(store.legacyURL)
            let destination = try store.open()
            let context = destination.mainContext
            let copied = try StoreSnapshot(context: context)
            #expect(copied == source)
            #expect(destination.configurations.first?.url != store.legacyURL)

            let games = try context.fetch(FetchDescriptor<Game>(sortBy: [SortDescriptor(\.sortOrder)]))
            let tasks = try context.fetch(FetchDescriptor<TaskItem>())
            let completions = try context.fetch(FetchDescriptor<CompletionRecord>())
            let images = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(games.count == 2)
            #expect(tasks.count == 1)
            #expect(completions.count == 1)
            #expect(images.count == 1)
            let game = try #require(games.first)
            let task = try #require(tasks.first)
            let completion = try #require(completions.first)
            let image = try #require(images.first)
            #expect(game.tasks.map(\.id) == [task.id])
            #expect(game.imageRecords.map(\.id) == [image.id])
            #expect(task.completionRecords.map(\.id) == [completion.id])
            #expect(completion.periodKey == "2026-11-16")
            #expect(image.imageFileNames == ["record.png"])
            #expect(game.imageFileName == "game.png")
            #expect(!game.notificationsEnabled)
            #expect(games.last?.notificationsEnabled == true)
        }
    }

    @Test func publishedStoreKeepsLaterChangesWithoutMigratingAgain() throws {
        try withStore { store in
            _ = try seed(store.legacyURL)
            let destination = try store.open()
            let game = try Game(name: "移行後の追加", sortOrder: 2)
            destination.mainContext.insert(game)
            try destination.mainContext.save()

            let reopened = try store.open(verify: { _, _ in
                Issue.record("公開済みストアで移行が再実行された")
                return false
            })
            #expect(reopened.configurations == destination.configurations)
            let games = try reopened.mainContext.fetch(FetchDescriptor<Game>())
            #expect(games.contains { $0.id == game.id })
            #expect(games.count == 3)
        }
    }

    @Test func validationFailureKeepsLegacyAndRetryUsesLatestData() throws {
        try withStore { store in
            _ = try seed(store.legacyURL)
            let fallback = try store.open(verify: { _, _ in false })
            #expect(fallback.configurations.first?.url == store.legacyURL)
            let unpublished = try FileManager.default.contentsOfDirectory(atPath: store.groupDirectory.path)
            #expect(unpublished.isEmpty)

            let game = try Game(name: "再試行前の追加", sortOrder: 2)
            fallback.mainContext.insert(game)
            try fallback.mainContext.save()

            let destination = try store.open()
            let games = try destination.mainContext.fetch(FetchDescriptor<Game>())
            #expect(games.contains { $0.id == game.id })
            #expect(games.count == 3)
        }
    }

    @Test func freshInstallPublishesSharedStoreAndMissingPublishedFileIsNotRecreated() throws {
        try withStore { store in
            let url = try initializeFreshStore(store)
            #expect(!FileManager.default.fileExists(atPath: store.legacyURL.path))
            try FileManager.default.removeItem(at: url)
            #expect(throws: (any Error).self) { try store.open() }
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func corruptedPublishedStoreThrowsWithoutReplacingFile() throws {
        try withStore { store in
            let url = try initializeFreshStore(store)
            let publishedURL = try PublishedStore.publishedURL(in: store.groupDirectory)
            #expect(publishedURL == url)
            let corruptContents = Data("破損したストア".utf8)
            try corruptContents.write(to: url, options: .atomic)

            #expect(throws: (any Error).self) { try store.open() }

            let contentsAfterOpen = try Data(contentsOf: url)
            #expect(contentsAfterOpen == corruptContents)
            let publishedURLAfterOpen = try PublishedStore.publishedURL(in: store.groupDirectory)
            #expect(publishedURLAfterOpen == url)
        }
    }

    @Test func publicationRequestsReloadOnlyAfterSuccessfulFirstPublication() throws {
        try withStore { store in
            _ = try seed(store.legacyURL)
            var reloadCount = 0
            _ = try store.open(didPublish: { reloadCount += 1 }, verify: { _, _ in false })
            #expect(reloadCount == 0)

            var publishedURL: URL?
            _ = try store.open(didPublish: {
                reloadCount += 1
                publishedURL = try? PublishedStore.publishedURL(in: store.groupDirectory)
            })
            #expect(reloadCount == 1)
            #expect(publishedURL != nil)

            _ = try store.open(didPublish: { reloadCount += 1 })
            #expect(reloadCount == 1)
        }
    }

    @Test func freshSharedStoreRequestsReloadOnPublication() throws {
        try withStore { store in
            var reloadCount = 0
            _ = try store.open(didPublish: { reloadCount += 1 })
            #expect(reloadCount == 1)
        }
    }

    private func initializeFreshStore(_ store: ApplicationStore) throws -> URL {
        let fresh = try store.open()
        let url = try #require(fresh.configurations.first?.url)
        #expect(url.deletingLastPathComponent().deletingLastPathComponent() == store.groupDirectory)
        let games = try fresh.mainContext.fetchCount(FetchDescriptor<Game>())
        #expect(games == 0)
        return url
    }

    private func seed(_ url: URL) throws -> StoreSnapshot {
        let container = try ApplicationStore.container(at: url)
        let context = container.mainContext
        let game = try Game(name: "移行対象", sortOrder: 0, weeklyResetWeekday: 6,
                            notificationsEnabled: false, note: "設定確認")
        game.imageFileName = "game.png"
        context.insert(game)
        context.insert(try Game(name: "別のゲーム", sortOrder: 1))
        let task = try TaskItem(title: "週次", game: game, sortOrder: 0, kind: .weekly, isEnabled: false)
        task.setCustomReset(time: ResetTime(hour: 8, minute: 25), weekday: 3)
        context.insert(task)
        context.insert(CompletionRecord(task: task, periodKey: "2026-11-16", completedAt: .now))
        context.insert(try GameImageRecord(game: game, periodKey: "2026-11-17", memo: "画像",
                                           imageFileNames: ["record.png"]))
        try context.save()
        return try StoreSnapshot(context: context)
    }

    private func withStore(_ body: (ApplicationStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let group = root.appendingPathComponent("group", isDirectory: true)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(ApplicationStore(legacyURL: root.appendingPathComponent("legacy.store"), groupDirectory: group))
    }
}
