import AppCore
import Foundation
import SwiftData
import Testing
@testable import DailyTasksGame

@MainActor
struct TodayCardDataTests {
    private var zone: TimeZone { TimeZone(secondsFromGMT: 0)! }

    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private func card(
        game: Game, tasks: [TaskItem], records: [CompletionRecord] = [],
        at value: String = "2026-11-30T10:00:00Z"
    ) throws -> TodayCardData {
        let date = try instant(value)
        return try #require(TodayCardData(game: game, tasks: tasks,
                                         recordsByTask: Dictionary(grouping: records, by: { $0.task.id }),
                                         date: date, timeZone: zone))
    }

    @Test func customDailyRowUsesItsPeriodAndCompletionRatherThanGameDay() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "個別日次", game: game, sortOrder: 0)
        task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let record = CompletionRecord(task: task, periodKey: "2026-11-29", completedAt: .now)
        let data = try card(game: game, tasks: [task], records: [record])
        #expect(data.tasks.map(\.periodKey) == ["2026-11-29"])
        #expect(data.tasks.map(\.isCompleted) == [true])
        #expect(data.progress.total == 1)
        #expect(data.progress.remaining == 0)
        let wrong = CompletionRecord(task: task, periodKey: "2026-11-30", completedAt: .now)
        let pending = try card(game: game, tasks: [task], records: [wrong])
        #expect(pending.tasks.map(\.isCompleted) == [false])
        #expect(pending.progress.total == 1)
        #expect(pending.progress.remaining == 1)
    }

    @Test func nextResetIsEarliestEnabledTaskBoundary() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let daily = try TaskItem(title: "既定日次", game: game, sortOrder: 0)
        let custom = try TaskItem(title: "個別日次", game: game, sortOrder: 1)
        custom.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let weekly = try TaskItem(title: "個別週次", game: game, sortOrder: 2, kind: .weekly)
        weekly.setCustomReset(time: .init(hour: 23, minute: 0), weekday: 2)
        let disabled = try TaskItem(title: "無効", game: game, sortOrder: 3, isEnabled: false)
        disabled.setCustomReset(time: .init(hour: 10, minute: 1), weekday: nil)
        let data = try card(game: game, tasks: [daily, custom, disabled, weekly])
        #expect(data.tasks.map(\.task.id) == [daily.id, custom.id, weekly.id])
        #expect(data.progress.total == 3)
        #expect(data.progress.remaining == 3)
        #expect(data.nextReset?.kind == .weekly)
        #expect(data.nextReset?.end == (try instant("2026-11-30T23:00:00Z")))
    }

    @Test func unsetDailyAndWeeklyKeepGamePeriods() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0, weeklyResetTime: .init(hour: 4, minute: 0))
        let daily = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let weekly = try TaskItem(title: "週次", game: game, sortOrder: 1, kind: .weekly)
        let now = try instant("2026-11-30T04:30:00Z")
        let periods = try #require(TaskCompletion.periods(for: game, now: now, timeZone: zone))
        let record = CompletionRecord(task: daily, periodKey: periods.daily.key, completedAt: now)
        let data = try card(game: game, tasks: [daily, weekly], records: [record], at: "2026-11-30T04:30:00Z")
        #expect(data.tasks.map(\.periodKey) == [periods.daily.key, periods.weekly.key])
        #expect(data.tasks.map(\.isCompleted) == [true, false])
        #expect(data.progress.total == 2)
        #expect(data.progress.remaining == 1)
        #expect(data.nextReset?.end == periods.daily.end)
    }

    @Test func noEnabledTasksHasNoRowsCountsOrNextReset() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let disabled = try TaskItem(title: "無効", game: game, sortOrder: 0, isEnabled: false)
        for tasks in [[], [disabled]] {
            let data = try card(game: game, tasks: tasks)
            #expect(data.tasks.isEmpty)
            #expect(data.progress.total == 0)
            #expect(data.progress.remaining == 0)
            #expect(!data.progress.isComplete)
            #expect(data.nextReset == nil)
        }
    }

    @Test func unresolvedPeriodsAreExcludedFromRowsCountsAndBoundary() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let valid = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let broken = try TaskItem(title: "不完全な週次", game: game, sortOrder: 1, kind: .weekly)
        // 通常のフォーム保存では作れない、不完全な個別設定を直接再現する。
        broken.customResetTime = .init(hour: 10, minute: 1)
        let records = [valid, broken].map { CompletionRecord(task: $0, periodKey: "2026-11-30", completedAt: .now) }
        for weekday in [nil, 0, 8] as [Int?] {
            broken.customResetWeekday = weekday
            let data = try card(game: game, tasks: [broken, valid], records: records)
            #expect(data.tasks.map(\.task.id) == [valid.id])
            #expect(data.progress.total == 1)
            #expect(data.progress.remaining == 0)
            #expect(data.nextReset?.end == (try instant("2026-12-01T05:00:00Z")))
            let empty = try card(game: game, tasks: [broken], records: records)
            #expect(empty.tasks.isEmpty)
            #expect(empty.progress.total == 0)
            #expect(empty.nextReset == nil)
        }
    }

    @Test func inactiveGameStillHasNoCard() throws {
        let game = try Game(name: "休止中", sortOrder: 0, isActive: false)
        let task = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let now = try instant("2026-11-30T10:00:00Z")
        #expect(TodayCardData(game: game, tasks: [task], recordsByTask: [:], date: now, timeZone: zone) == nil)
    }

    @Test func boundaryRefreshAndTaskTogglePreserveStaleDisplayedPeriod() throws {
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "個別日次", game: game, sortOrder: 0)
        context.insert(game)
        context.insert(task)
        task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let old = CompletionRecord(task: task, periodKey: "2026-11-29", completedAt: .now)
        context.insert(old)
        try context.save()
        let before = try card(game: game, tasks: [task], records: [old], at: "2026-11-30T23:58:59Z")
        #expect(before.tasks.first?.isCompleted == true)
        let boundary = try instant("2026-11-30T23:59:00Z")
        try TaskCompletion.toggleDisplayedTaskPeriod(before.tasks.first?.periodKey, for: task,
                                                      context: context, now: boundary, timeZone: zone)
        let unchanged = try context.fetch(FetchDescriptor<CompletionRecord>())
        #expect(unchanged.map(\.id) == [old.id])
        let after = try card(game: game, tasks: [task], records: unchanged, at: "2026-11-30T23:59:00Z")
        #expect(after.tasks.first?.periodKey == "2026-11-30")
        #expect(after.progress.remaining == 1)
        try TaskCompletion.toggleDisplayedTaskPeriod(after.tasks.first?.periodKey, for: task,
                                                      context: context, now: boundary, timeZone: zone)
        let completed = try card(game: game, tasks: [task], records: context.fetch(FetchDescriptor<CompletionRecord>()),
                                 at: "2026-11-30T23:59:00Z")
        #expect(completed.progress.remaining == 0)
        #expect(completed.progress.total == 1)
    }

    @Test func customWeeklyPeriodIsIndependentOfGameWeeklyReset() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "火曜4時の週次", game: game, sortOrder: 0, kind: .weekly)
        task.setCustomReset(time: .init(hour: 4, minute: 0), weekday: 3)
        let record = CompletionRecord(task: task, periodKey: "2026-11-24", completedAt: .now)
        let data = try card(game: game, tasks: [task], records: [record])
        #expect(data.tasks.first?.periodKey == "2026-11-24")
        #expect(data.tasks.first?.isCompleted == true)
        #expect(data.nextReset?.end == (try instant("2026-12-01T04:00:00Z")))
    }
}
