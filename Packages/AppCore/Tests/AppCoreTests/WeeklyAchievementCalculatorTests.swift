import AppCore
import Foundation
import Testing

struct WeeklyAchievementCalculatorTests {
    private let timeZone = TimeZone(secondsFromGMT: 9 * 3600)!

    private func date(_ month: Int, _ day: Int, hour: Int = 12) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return try #require(calendar.date(from: DateComponents(
            year: 2026, month: month, day: day, hour: hour
        )))
    }

    private func days(
        on date: Date, taskResetHours: [Int], completed: [Int: String] = [:]
    ) throws -> [AchievementCalculator.DayAchievement] {
        let tasks: [AchievementCalculator.DailyTask] = taskResetHours.map {
            .init(id: UUID(), reset: .init(hour: $0, minute: 0), isEnabled: true)
        }
        let records: [AchievementCalculator.Completion] = completed.map { index, key in
            .init(taskID: tasks[index].id, periodKey: key)
        }
        let result = try #require(AchievementCalculator.calculate(
            gameReset: .init(hour: 5, minute: 0), tasks: tasks, completions: records,
            now: date, gameDays: date...date, calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        ))
        #expect(result.days.count == 1)
        return result.days
    }

    @Test func totalsUseTaskCountsForAllGamesAndForSelectedGame() throws {
        let now = try date(12, 2)
        let gameA = UUID()
        let gameB = UUID()
        let inputs = [
            gameA: try days(on: now, taskResetHours: [5, 5], completed: [
                0: "2026-12-02", 1: "2026-12-02"
            ]),
            // 23時リセットのタスクはゲーム日の中点17時では前日の期間に属する。
            gameB: try days(on: now, taskResetHours: [23, 5, 5, 5], completed: [0: "2026-12-01"])
        ]
        let allWeeks = try #require(WeeklyAchievementCalculator.calculate(
            daysByGame: inputs, now: now, timeZone: timeZone
        ))
        let selectedWeeks = try #require(WeeklyAchievementCalculator.calculate(
            daysByGame: inputs, gameID: gameB, now: now, timeZone: timeZone
        ))
        let all = try #require(allWeeks.last)
        let selected = try #require(selectedWeeks.last)
        #expect(all.completedTaskCount == 3)
        #expect(all.requiredTaskCount == 6)
        #expect(all.achievementRate == 0.5)
        #expect(selected.completedTaskCount == 1)
        #expect(selected.requiredTaskCount == 4)
        #expect(selected.achievementRate == 0.25)
    }

    @Test func sundayAndMondayBelongToDifferentWeeks() throws {
        let now = try date(11, 30)
        let monday = try days(on: now, taskResetHours: [5, 5])
        let sunday = try days(on: date(11, 29), taskResetHours: [5], completed: [0: "2026-11-29"])
        let weeks = try #require(WeeklyAchievementCalculator.calculate(
            daysByGame: [UUID(): monday + sunday], now: now, timeZone: timeZone
        ))
        let starts = try [9, 16, 23, 30].map { try date(11, $0, hour: 0) }
        let ends = try [date(11, 15, hour: 0), date(11, 22, hour: 0),
                        date(11, 29, hour: 0), date(12, 6, hour: 0)]
        #expect(weeks.map(\.startDate) == starts)
        #expect(weeks.map(\.endDate) == ends)
        #expect(weeks.map(\.completedTaskCount) == [0, 0, 1, 0])
        #expect(weeks.map(\.requiredTaskCount) == [0, 0, 1, 2])
        #expect(weeks.map(\.isCurrentWeek) == [false, false, false, true])
    }

    @Test func futureGameDayIsExcludedEvenOnSameCalendarDate() throws {
        let now = try date(12, 2, hour: 4)
        let previous = try days(on: now, taskResetHours: [5])
        let future = try days(on: date(12, 2), taskResetHours: [5], completed: [0: "2026-12-02"])
        let weeks = try #require(WeeklyAchievementCalculator.calculate(
            daysByGame: [UUID(): previous + future], now: now, timeZone: timeZone
        ))
        let current = try #require(weeks.last)
        #expect(current.completedTaskCount == 0)
        #expect(current.requiredTaskCount == 1)
        #expect(current.achievementRate == 0)
    }

    @Test func zeroRequiredTasksShowNoRateAndKeepWeekPosition() throws {
        let now = try date(12, 2)
        let zero = try days(on: now, taskResetHours: [])
        let uncompleted = try days(on: date(11, 29), taskResetHours: [5])
        let weeks = try #require(WeeklyAchievementCalculator.calculate(
            daysByGame: [UUID(): zero + uncompleted], now: now, timeZone: timeZone
        ))
        #expect(weeks.map(\.requiredTaskCount) == [0, 0, 1, 0])
        #expect(weeks.map(\.achievementRate) == [nil, nil, 0, nil])
    }
}
