import AppCore
import Foundation
import SwiftData
import Testing
@testable import DailyTasksGame

@MainActor
struct GameDetailDataTests {
    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private var zone: TimeZone { TimeZone(secondsFromGMT: 0)! }

    @Test func calendarStatesComeFromAchievementAndCounts() throws {
        let now = try instant("2026-11-29T18:00:00Z")
        let ids = [UUID(), UUID()]
        let tasks = ids.map { AchievementCalculator.DailyTask(id: $0, reset: .init(hour: 0, minute: 0), isEnabled: true) }
        for completed in 0...2 {
            let result = try #require(AchievementCalculator.calculate(
                gameReset: .init(hour: 0, minute: 0), tasks: tasks,
                completions: ids.prefix(completed).map { .init(taskID: $0, periodKey: "2026-11-29") },
                now: now, gameDays: now...now, calendar: Calendar(identifier: .gregorian), timeZone: zone
            ))
            let day = try #require(result.days.first)
            let state = GameDetailData.state(achievement: day, gameDayStart: day.period.start, todayStart: day.period.start)
            #expect(state == [.unachieved, .partial, .achieved][completed])
            #expect(GameDetailData.state(achievement: day, gameDayStart: day.period.end, todayStart: day.period.start) == .future)
        }
    }

    @Test func missingCalculationIsNotUnachieved() throws {
        let today = try instant("2026-11-29T00:00:00Z")
        #expect(GameDetailData.state(achievement: nil, gameDayStart: today, todayStart: today) == .unavailable)
        #expect(GameDetailData.state(achievement: nil, gameDayStart: today.addingTimeInterval(86400), todayStart: today) == .future)
    }

    @Test func inputsExcludeDisabledWeeklyAndOtherGameTasksAndRecords() throws {
        let game = try Game(name: "休止中のゲーム", sortOrder: 0, isActive: false)
        let otherGame = try Game(name: "別ゲーム", sortOrder: 1)
        let enabled = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let disabled = try TaskItem(title: "無効", game: game, sortOrder: 1, isEnabled: false)
        let weekly = try TaskItem(title: "週次", game: game, sortOrder: 2, kind: .weekly)
        let other = try TaskItem(title: "別ゲーム", game: otherGame, sortOrder: 0)
        let tasks = [enabled, disabled, weekly, other]
        let now = try instant("2026-11-29T18:00:00Z")
        let records = tasks.map { CompletionRecord(task: $0, periodKey: "2026-11-29", completedAt: now) }
        let input = try #require(GameDetailData.inputs(game: game, tasks: tasks, records: records))
        #expect(input.tasks.map(\.id) == [enabled.id])
        #expect(input.tasks.map(\.isEnabled) == [true])
        #expect(input.completions.map(\.taskID) == [enabled.id])
    }

    @Test func individualResetIsReflectedInInputsAndCalendar() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let daily = try TaskItem(title: "既定", game: game, sortOrder: 0)
        let custom = try TaskItem(title: "個別", game: game, sortOrder: 1)
        custom.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let now = try instant("2026-11-29T18:00:00Z")
        let records = [CompletionRecord(task: daily, periodKey: "2026-11-29", completedAt: now),
                       CompletionRecord(task: custom, periodKey: "2026-11-28", completedAt: now)]
        let input = try #require(GameDetailData.inputs(game: game, tasks: [daily, custom], records: records))
        #expect(input.reset == .init(hour: 5, minute: 0))
        #expect(input.tasks.map(\.reset) == [.init(hour: 5, minute: 0), .init(hour: 23, minute: 59)])
        let data = try #require(GameDetailData.snapshot(game: game, tasks: [daily, custom], records: records,
                                                       now: now, month: nil, timeZone: zone))
        #expect(data.days.first { $0.key == "2026-11-29" }?.state == .achieved)
        #expect(data.result?.currentStreak == 1)
    }

    @Test func initialMonthUsesGameDayBeforeCalendarMonthBoundary() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let now = try instant("2026-11-01T04:59:59Z")
        let data = try #require(GameDetailData.snapshot(game: game, tasks: [], records: [], now: now, month: nil, timeZone: zone))
        #expect(data.title == "2026年10月")
        #expect(data.days.count == 31)
        #expect(data.days.first?.key == "2026-10-01")
        #expect(data.days.last?.key == "2026-10-31")
        #expect(data.days.last?.state == .unachieved)
        #expect(data.result?.currentStreak == 0)
    }

    @Test func futureMonthIsUnmarkedRatherThanUnachieved() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let data = try #require(GameDetailData.snapshot(
            game: game, tasks: [], records: [], now: instant("2026-11-29T18:00:00Z"),
            month: instant("2026-12-01T00:00:00Z"), timeZone: zone
        ))
        #expect(data.days.count == 31)
        #expect(data.days.allSatisfy { $0.state == .future })
        #expect(data.leadingEmptyCount == 2)
    }

    @Test func longestStreakIncludesRecordsBeforeDisplayedMonth() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0, resetTime: .init(hour: 0, minute: 0))
        let task = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let now = try instant("2026-11-02T18:00:00Z")
        let records = ["2026-10-30", "2026-10-31", "2026-11-01"].map {
            CompletionRecord(task: task, periodKey: $0, completedAt: now)
        }
        let data = try #require(GameDetailData.snapshot(game: game, tasks: [task], records: records,
                                                       now: now, month: nil, timeZone: zone))
        #expect(data.title == "2026年11月")
        #expect(data.result?.longestStreak == 3)
        #expect(data.result?.currentStreak == 3)
    }

    @Test func resetLabelsIncludeWeekdayTimeAndCustomMarker() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let task = try TaskItem(title: "日次", game: game, sortOrder: 0)
        #expect(GameDetailData.resetLabel(for: task) == "デイリー · 05:00")
        task.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        #expect(GameDetailData.resetLabel(for: task) == "デイリー · 23:59（個別）")
        task.kind = .weekly
        task.setCustomReset(time: .init(hour: 4, minute: 15), weekday: 3)
        #expect(GameDetailData.resetLabel(for: task) == "ウィークリー · 火曜 04:15（個別）")
        task.setCustomReset(time: nil, weekday: nil)
        #expect(GameDetailData.resetLabel(for: task) == "ウィークリー · 月曜 05:00")
    }

    @Test func calendarKeepsAllDatesAcrossDaylightSaving() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0, resetTime: .init(hour: 2, minute: 30))
        let timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let data = try #require(GameDetailData.snapshot(
            game: game, tasks: [], records: [], now: instant("2026-03-08T07:00:00Z"), month: nil, timeZone: timeZone
        ))
        #expect(data.days.count == 31)
        #expect(data.days.map(\.number) == Array(1...31))
        #expect(data.days[7].state == .unachieved)
        #expect(data.days[8].state == .future)
    }
}
