import AppCore
import Foundation
import SwiftData
import Testing
@testable import DailyTasksGame

@MainActor
struct WidgetTaskSummaryTests {
    private let zone = TimeZone(secondsFromGMT: 0)!
    // 2026-12-02 水曜 03:00 UTC。週次リセットの月曜から2日後。
    private let now = Date(timeIntervalSince1970: 1_796_180_400)

    @Test func countsPendingDailyAndWeeklyAndExcludesInactiveOrDisabled() throws {
        let first = try Game(name: "ゲームA", sortOrder: 1)
        let second = try Game(name: "ゲームB", sortOrder: 0)
        let inactive = try Game(name: "休止中", sortOrder: 2, isActive: false)
        _ = try addTask("日次", to: first)
        _ = try addTask("週次", to: first, kind: .weekly)
        _ = try addTask("無効", to: first, enabled: false)
        _ = try addTask("休止中の日次", to: inactive)
        let done = try addTask("完了した週次", to: second, kind: .weekly)
        complete(done, key: "2026-11-30")

        let summary = WidgetTaskSummary(games: [inactive, second, first], date: now, timeZone: zone)
        #expect(summary.remaining == 2)
        #expect(summary.games.map(\.name) == ["ゲームA", "ゲームB"])
        #expect(summary.games.map { $0.progress.remaining } == [2, 0])
        #expect(summary.games.map { $0.progress.total } == [2, 1])
    }

    @Test func unresolvedWeeklyTaskDoesNotCountAlongsideValidTask() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        _ = try addTask("未完了の日次", to: game)
        let unresolved = try addTask("曜日がない週次", to: game, kind: .weekly)
        // 通常の保存では作れない、時刻だけの個別設定を再現する。
        unresolved.customResetTime = .init(hour: 4, minute: 0)
        try #require(TaskCompletion.period(for: unresolved, now: now, timeZone: zone) == nil)

        let summary = WidgetTaskSummary(games: [game], date: now, timeZone: zone)
        let row = try #require(summary.games.first)
        #expect(summary.games.map(\.id) == [game.id])
        #expect(row.progress.remaining == 1)
        #expect(row.progress.total == 1)
        #expect(summary.remaining == 1)
        #expect(summary.state == .remaining)
    }

    @Test func unresolvedWeeklyTaskWithCompletionRecordDoesNotCountAlongsideValidTask() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        _ = try addTask("未完了の日次", to: game)
        let unresolved = try addTask("曜日がない週次", to: game, kind: .weekly)
        unresolved.customResetTime = .init(hour: 4, minute: 0)
        try #require(TaskCompletion.period(for: unresolved, now: now, timeZone: zone) == nil)
        complete(unresolved, key: "2026-11-30")

        let summary = WidgetTaskSummary(games: [game], date: now, timeZone: zone)
        let row = try #require(summary.games.first)
        #expect(summary.games.map(\.id) == [game.id])
        #expect(row.progress.remaining == 1)
        #expect(row.progress.total == 1)
        #expect(summary.remaining == 1)
        #expect(summary.state == .remaining)
    }

    @Test func gameWithOnlyUnresolvedTasksKeepsZeroCountRow() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let unresolved = try addTask("曜日がない週次", to: game, kind: .weekly)
        unresolved.customResetTime = .init(hour: 4, minute: 0)
        try #require(TaskCompletion.period(for: unresolved, now: now, timeZone: zone) == nil)

        let summary = WidgetTaskSummary(games: [game], date: now, timeZone: zone)
        let row = try #require(summary.visibleGames.first)
        #expect(summary.games.map(\.id) == [game.id])
        #expect(row.progress.remaining == 0)
        #expect(row.progress.total == 0)
        #expect(summary.remaining == 0)
        #expect(summary.state == .noTasks)
    }

    @Test func emptyStatesAndOverflowHaveDistinctResults() throws {
        let inactive = try Game(name: "休止中", sortOrder: 0, isActive: false)
        let active = try Game(name: "有効", sortOrder: 0)
        let empty = WidgetTaskSummary(games: [], date: now, timeZone: zone)
        #expect(empty.state == .noGames)
        let paused = WidgetTaskSummary(games: [inactive], date: now, timeZone: zone)
        #expect(paused.state == .noActiveGames)
        let noTasks = WidgetTaskSummary(games: [active], date: now, timeZone: zone)
        #expect(noTasks.state == .noTasks)

        let task = try addTask("完了", to: active, kind: .weekly)
        complete(task, key: "2026-11-30")
        let done = WidgetTaskSummary(games: [active], date: now, timeZone: zone)
        #expect(done.state == .complete)

        let games = try (0..<4).map { order in
            let game = try Game(name: "ゲーム\(order)", sortOrder: order)
            _ = try addTask("残り", to: game)
            return game
        }
        let overflow = WidgetTaskSummary(games: games.reversed(), date: now, timeZone: zone)
        #expect(overflow.remaining == 4)
        #expect(overflow.visibleGames.map(\.name) == ["ゲーム0", "ゲーム1", "ゲーム2"])
        #expect(overflow.hiddenGameCount == 1)
    }

    @Test func timelineRecountsAtCustomAndSharedGameBoundaries() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0, weeklyResetWeekday: 4)
        let custom = try addTask("個別", to: game)
        custom.setCustomReset(time: ResetTime(hour: 4, minute: 0), weekday: nil)
        let daily = try addTask("日次", to: game)
        let weekly = try addTask("週次", to: game, kind: .weekly)
        complete(custom, key: "2026-12-01")
        complete(daily, key: "2026-12-01")
        complete(weekly, key: "2026-11-25")

        let timeline = WidgetTaskSummary.timeline(games: [game], now: now, timeZone: zone)
        #expect(timeline.map(\.date) == [now, now.addingTimeInterval(3600), now.addingTimeInterval(7200)])
        #expect(timeline.map { $0.summary.remaining } == [0, 1, 3])
    }

    @Test func readerRequiresPublishedStoreAndDisablesSaves() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let pointer = PublishedStore.publicationURL(in: directory)
        let url = PublishedStore.storeURL(in: directory, id: id)
        #expect(throws: (any Error).self) { try PublishedStore.readOnlyContainer(in: directory) }
        try Data("invalid".utf8).write(to: pointer)
        #expect(throws: (any Error).self) { try PublishedStore.readOnlyContainer(in: directory) }
        try Data(id.uuidString.utf8).write(to: pointer)
        #expect(throws: (any Error).self) { try PublishedStore.readOnlyContainer(in: directory) }
        #expect(!FileManager.default.fileExists(atPath: url.path))

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = try ApplicationStore.container(at: url)
        source.mainContext.insert(try Game(name: "公開済み", sortOrder: 0))
        try source.mainContext.save()
        let reader = try PublishedStore.readOnlyContainer(in: directory)
        #expect(reader.configurations.first?.allowsSave == false)
        let games = try reader.mainContext.fetch(FetchDescriptor<Game>())
        #expect(games.map(\.name) == ["公開済み"])
    }

    private func addTask(
        _ title: String, to game: Game, kind: TaskKind = .daily, enabled: Bool = true
    ) throws -> TaskItem {
        let task = try TaskItem(title: title, game: game, sortOrder: game.tasks.count, kind: kind, isEnabled: enabled)
        game.tasks.append(task)
        return task
    }

    private func complete(_ task: TaskItem, key: String) {
        task.completionRecords.append(CompletionRecord(task: task, periodKey: key, completedAt: now))
    }
}
