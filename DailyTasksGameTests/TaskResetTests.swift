import Foundation
import AppCore
import SwiftData
import Testing
@testable import DailyTasksGame

@MainActor
struct TaskResetTests {
    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private func context(at url: URL? = nil) throws -> ModelContext {
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self])
        let config: ModelConfiguration
        if let url {
            config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        context.autosaveEnabled = false
        return context
    }

    private func withStore(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appendingPathComponent("test.store"))
    }

    @Test func unsetDailyAndWeeklyUseGameSettings() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0, resetTime: .init(hour: 4, minute: 30),
                            weeklyResetWeekday: 3, weeklyResetTime: .init(hour: 6, minute: 15))
        for kind in [TaskKind.daily, .weekly] {
            let task = try TaskItem(title: "タスク", game: game, sortOrder: 0, kind: kind)
            #expect(task.customResetTime == nil)
            #expect(task.customResetWeekday == nil)
            let reset = try #require(TaskCompletion.effectiveReset(for: task))
            #expect(reset.time == (kind == .daily ? game.resetTime : game.weeklyResetTime))
            #expect(reset.weekday == (kind == .daily ? nil : game.weeklyResetWeekday))
        }
    }

    @Test func customSettingsTakePriorityAndRemovalRestoresGameSettings() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        for kind in [TaskKind.daily, .weekly] {
            let task = try TaskItem(title: "タスク", game: game, sortOrder: 0, kind: kind)
            task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: 7)
            game.resetTime = .init(hour: 8, minute: 0)
            game.weeklyResetTime = .init(hour: 9, minute: 0)
            let custom = try #require(TaskCompletion.effectiveReset(for: task))
            #expect(custom.time == ResetTime(hour: 23, minute: 59))
            #expect(custom.weekday == (kind == .weekly ? 7 : nil))
            task.setCustomReset(time: nil, weekday: nil)
            let inherited = try #require(TaskCompletion.effectiveReset(for: task))
            #expect(inherited.time == (kind == .daily ? game.resetTime : game.weeklyResetTime))
            #expect(task.customResetWeekday == nil)
        }
    }

    @Test func changingKindClearsCustomSettingsAndOnlyItsRecords() throws {
        for original in [TaskKind.daily, .weekly] {
            let context = try context()
            let game = try Game(name: "ゲーム", sortOrder: 0)
            let task = try TaskItem(title: "変更対象", game: game, sortOrder: 0, kind: original)
            let other = try TaskItem(title: "別タスク", game: game, sortOrder: 1)
            context.insert(game)
            context.insert(task)
            context.insert(other)
            task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: 7)
            context.insert(CompletionRecord(task: task, periodKey: "2026-11-29", completedAt: .now))
            let preserved = CompletionRecord(task: other, periodKey: "2026-11-29", completedAt: .now)
            context.insert(preserved)
            try context.save()
            task.changeKind(to: original == .daily ? .weekly : .daily, context: context)
            try context.save()
            #expect(task.kind != original)
            #expect(task.customResetTime == nil)
            #expect(task.customResetWeekday == nil)
            let records = try context.fetch(FetchDescriptor<CompletionRecord>())
            #expect(records.map(\.id) == [preserved.id])
        }
    }

    @Test func sameKindKeepsSettingsAndCompletionRecords() throws {
        let context = try context()
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "タスク", game: game, sortOrder: 0)
        context.insert(game)
        context.insert(task)
        task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let record = CompletionRecord(task: task, periodKey: "2026-11-29", completedAt: .now)
        context.insert(record)
        try context.save()
        task.changeKind(to: .daily, context: context)
        try context.save()
        #expect(task.customResetTime == ResetTime(hour: 23, minute: 59))
        #expect(try context.fetch(FetchDescriptor<CompletionRecord>()).map(\.id) == [record.id])
    }

    @Test func customSettingsSurviveReopeningStore() throws {
        try withStore { url in
            @MainActor func seed() throws {
                let context = try context(at: url)
                let game = try Game(name: "ゲーム", sortOrder: 0)
                context.insert(game)
                for kind in [TaskKind.daily, .weekly] {
                    let task = try TaskItem(title: kind.rawValue, game: game, sortOrder: 0, kind: kind)
                    context.insert(task)
                    task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: 7)
                }
                try context.save()
            }
            try seed()
            let reopened = try context(at: url)
            let tasks = try reopened.fetch(FetchDescriptor<TaskItem>())
            #expect(tasks.count == 2)
            for task in tasks {
                #expect(task.customResetTime == ResetTime(hour: 23, minute: 59))
                #expect(task.customResetWeekday == (task.kind == .weekly ? 7 : nil))
            }
        }
    }

    @Test func resetChangesAndRemovalPreserveRecordsAndApplyImmediately() throws {
        let context = try context()
        let zone = try #require(TimeZone(identifier: "Etc/UTC"))
        let now = try instant("2026-11-29T10:00:00Z")
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "タスク", game: game, sortOrder: 0)
        context.insert(game)
        context.insert(task)
        try TaskCompletion.apply(.complete, to: task, context: context, now: now, timeZone: zone)
        let before = try context.fetch(FetchDescriptor<CompletionRecord>())
        let recordID = try #require(before.first?.id)
        #expect(before.first?.periodKey == "2026-11-29")
        task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        try context.save()
        #expect(TaskCompletion.period(for: task, now: now, timeZone: zone)?.key == "2026-11-28")
        task.setCustomReset(time: nil, weekday: nil)
        try context.save()
        #expect(TaskCompletion.period(for: task, now: now, timeZone: zone)?.key == "2026-11-29")
        let after = try context.fetch(FetchDescriptor<CompletionRecord>())
        #expect(after.map(\.id) == [recordID])
        #expect(after.first?.periodKey == "2026-11-29")
        #expect(after.first?.completedAt == now)
    }

    @Test func customDailyAndWeeklyBoundaryRejectStaleDisplayedKey() throws {
        let zone = try #require(TimeZone(identifier: "Etc/UTC"))
        let boundary = try instant("2026-11-30T23:00:00Z")
        for kind in [TaskKind.daily, .weekly] {
            let context = try context()
            let game = try Game(name: "ゲーム", sortOrder: 0)
            let task = try TaskItem(title: "タスク", game: game, sortOrder: 0, kind: kind)
            context.insert(game)
            context.insert(task)
            task.setCustomReset(time: .init(hour: 23, minute: 0), weekday: 2)
            let previous = try #require(TaskCompletion.period(for: task, now: boundary.addingTimeInterval(-1), timeZone: zone))
            let current = try #require(TaskCompletion.period(for: task, now: boundary, timeZone: zone))
            #expect(current.key == "2026-11-30")
            #expect(previous.key == (kind == .daily ? "2026-11-29" : "2026-11-23"))
            #expect(previous.end == boundary)
            try TaskCompletion.toggleDisplayedTaskPeriod(previous.key, for: task, context: context, now: boundary, timeZone: zone)
            #expect(try context.fetch(FetchDescriptor<CompletionRecord>()).isEmpty)
            try TaskCompletion.toggleDisplayedTaskPeriod(current.key, for: task, context: context, now: boundary, timeZone: zone)
            #expect(try context.fetch(FetchDescriptor<CompletionRecord>()).map(\.periodKey) == [current.key])
            try TaskCompletion.toggleDisplayedTaskPeriod(current.key, for: task, context: context, now: boundary, timeZone: zone)
            #expect(try context.fetch(FetchDescriptor<CompletionRecord>()).isEmpty)
        }
    }

    @Test func legacyStoreMigratesWithUnsetOverridesAndPreservesData() throws {
        let fixture = try #require(Bundle(for: TaskResetFixtureAnchor.self)
            .url(forResource: "TaskResetLegacy", withExtension: "sqlite"))
        try withStore { url in
            try FileManager.default.copyItem(at: fixture, to: url)
            let context = try context(at: url)
            let games = try context.fetch(FetchDescriptor<Game>())
            let game = try #require(games.first)
            #expect(games.count == 1)
            #expect(game.name == "移行確認ゲーム")
            #expect(game.resetTime == ResetTime(hour: 4, minute: 30))
            #expect(game.weeklyResetWeekday == 3)
            #expect(game.weeklyResetTime == ResetTime(hour: 6, minute: 15))
            let tasks = try context.fetch(FetchDescriptor<TaskItem>())
            #expect(tasks.count == 2)
            #expect(Set(tasks.map(\.title)) == Set(["移行デイリー", "移行ウィークリー"]))
            #expect(tasks.filter { $0.kind == .weekly }.count == 1)
            for task in tasks {
                #expect(task.customResetTime == nil)
                #expect(task.customResetWeekday == nil)
                #expect(task.game.id == game.id)
                #expect(task.completionRecords.count == 1)
            }
            let records = try context.fetch(FetchDescriptor<CompletionRecord>())
            #expect(records.count == 2)
            #expect(records.allSatisfy { $0.periodKey == "2026-11-29" })
            #expect(records.allSatisfy { $0.completedAt == Date(timeIntervalSince1970: 1_800_000_000) })
        }
    }
}

private final class TaskResetFixtureAnchor: NSObject {}
