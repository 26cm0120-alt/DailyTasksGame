import Foundation
import Testing
import AppCore

struct NotificationScheduleCalculatorTests {
    private typealias Calculator = NotificationScheduleCalculator
    private let reset = GameDayCalculator.ResetTime(hour: 5, minute: 0)

    private func instant(_ localTime: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: localTime + ":00+09:00"))
    }

    private func game(
        _ tasks: [Calculator.Task], active: Bool = true, notificationsEnabled: Bool = true
    ) -> Calculator.Game {
        .init(id: UUID(), name: "テストゲーム", isActive: active, notificationsEnabled: notificationsEnabled,
              dailyReset: reset, tasks: tasks)
    }

    private func schedules(
        _ games: [Calculator.Game], now: String, lead: Int = 15
    ) throws -> [Calculator.Schedule] {
        let timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        return Calculator.schedules(
            games: games, leadTimeMinutes: lead, now: try instant(now),
            calendar: Calendar(identifier: .gregorian), timeZone: timeZone
        )
    }

    @Test(arguments: [0, 15])
    func dailySchedule(lead: Int) throws {
        let active = game([
            .init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: []),
            .init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: ["2026-12-05"]),
            .init(recurrence: .daily(reset), isEnabled: false, completedPeriodKeys: [])
        ])
        let result = try schedules([active], now: "2026-12-05T05:00", lead: lead)
        let first = try #require(result.first)
        let expected = try instant(lead == 0 ? "2026-12-06T05:00" : "2026-12-06T04:45")
        #expect(first.gameID == active.id)
        #expect(first.gameName == active.name)
        #expect(first.fireDate == expected)
        #expect(first.dailyRemaining == 1)
        #expect(first.weeklyRemaining == 0)
    }

    @Test func completedAndPausedGamesAreExcluded() throws {
        let done = game([
            .init(recurrence: .daily(reset), isEnabled: true,
                  completedPeriodKeys: ["2026-12-05", "2026-12-06", "2026-12-07"])
        ])
        let paused = game([
            .init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: [])
        ], active: false)
        let result = try schedules([done, paused], now: "2026-12-05T05:00")
        #expect(result.isEmpty)
    }

    @Test func onlyActiveGamesWithNotificationsEnabledAreScheduled() throws {
        let tasks: [Calculator.Task] = [
            .init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: [])
        ]
        let enabled = game(tasks)
        let disabled = game(tasks, notificationsEnabled: false)
        let paused = game(tasks, active: false)
        let pausedAndDisabled = game(tasks, active: false, notificationsEnabled: false)
        let now = "2026-12-05T05:00"

        let result = try schedules([disabled, enabled, paused, pausedAndDisabled], now: now)
        let expected = try schedules([enabled], now: now)
        #expect(expected.count == 3)
        #expect(result == expected)
    }

    @Test func customDailyResetUsesGameDayMidpoint() throws {
        // ゲーム日の中間は土曜17時。タスク期間は金曜20時開始で、発火時とは異なる。
        let customReset = GameDayCalculator.ResetTime(hour: 20, minute: 0)
        let active = game([
            .init(recurrence: .daily(customReset), isEnabled: true, completedPeriodKeys: ["2026-12-04"])
        ])
        let result = try schedules([active], now: "2026-12-05T05:00")
        #expect(result.count == 2)
        let first = try #require(result.first)
        #expect(first.fireDate == (try instant("2026-12-07T04:45")))
    }

    @Test func weeklyDeadlineDayFollowsFireTime() throws {
        let sameTime = game([
            .init(recurrence: .weekly(weekday: 2, reset: reset), isEnabled: true, completedPeriodKeys: [])
        ])
        let earlierReset = GameDayCalculator.ResetTime(hour: 4, minute: 0)
        let earlier = game([
            .init(recurrence: .weekly(weekday: 2, reset: earlierReset), isEnabled: true, completedPeriodKeys: []),
            .init(recurrence: .weekly(weekday: 2, reset: earlierReset), isEnabled: true,
                  completedPeriodKeys: ["2026-11-30"]),
            .init(recurrence: .weekly(weekday: 2, reset: earlierReset), isEnabled: false, completedPeriodKeys: [])
        ])
        let result = try schedules([sameTime, earlier], now: "2026-12-05T05:00")
        #expect(result.count == 2)

        let sameTimeSchedule = try #require(result.first { $0.gameID == sameTime.id })
        #expect(sameTimeSchedule.fireDate == (try instant("2026-12-07T04:45")))
        #expect(sameTimeSchedule.dailyRemaining == 0)
        #expect(sameTimeSchedule.weeklyRemaining == 1)

        let earlierSchedule = try #require(result.first { $0.gameID == earlier.id })
        #expect(earlierSchedule.fireDate == (try instant("2026-12-06T04:45")))
        #expect(earlierSchedule.dailyRemaining == 0)
        #expect(earlierSchedule.weeklyRemaining == 1)
    }

    @Test func fireExactlyAtWeeklyDeadlineDoesNotCountForEndingWeek() throws {
        let active = game([
            .init(recurrence: .weekly(weekday: 2, reset: reset), isEnabled: true, completedPeriodKeys: [])
        ])
        let result = try schedules([active], now: "2026-12-05T05:00", lead: 0)
        #expect(result.count == 1)
        let first = try #require(result.first)
        #expect(first.fireDate == (try instant("2026-12-06T05:00")))
    }

    @Test(arguments: ["2026-12-06T04:45", "2026-12-06T04:50"])
    func limitsScheduleToThreeFutureGameDays(now: String) throws {
        let active = game([
            .init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: [])
        ])
        let result = try schedules([active], now: now)
        let expected = try ["2026-12-07T04:45", "2026-12-08T04:45", "2026-12-09T04:45"].map(instant)
        #expect(result.map(\.fireDate) == expected)
    }
}
