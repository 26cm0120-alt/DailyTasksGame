import Foundation
import Testing
import AppCore

struct AchievementCalculatorTests {
    private let taskID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let otherID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private func task(_ id: UUID, hour: Int = 5, minute: Int = 0, enabled: Bool = true) -> AchievementCalculator.DailyTask {
        .init(id: id, reset: .init(hour: hour, minute: minute), isEnabled: enabled)
    }

    private func records(_ keys: [String], id: UUID? = nil) -> [AchievementCalculator.Completion] {
        keys.map { .init(taskID: id ?? taskID, periodKey: $0) }
    }

    private func calculate(
        tasks: [AchievementCalculator.DailyTask], records: [AchievementCalculator.Completion],
        now: String = "2026-11-29T10:00:00Z",
        from: String = "2026-11-25T05:00:00Z", through: String = "2026-11-29T05:00:00Z",
        gameHour: Int = 5, zone: String = "Etc/UTC"
    ) throws -> AchievementCalculator.Result {
        let timeZone = try #require(TimeZone(identifier: zone))
        return try #require(AchievementCalculator.calculate(
            gameReset: .init(hour: gameHour, minute: 0), tasks: tasks, completions: records,
            now: instant(now), gameDays: instant(from)...instant(through),
            calendar: Calendar(identifier: .gregorian), timeZone: timeZone
        ))
    }

    @Test func midpointMapsEarlierAndLaterTaskResets() throws {
        // ゲーム日5:00〜翌5:00の中点17:00。17時の直前・同時・直後のリセットを比較する。
        for (hour, minute, key) in [(16, 59, "2026-11-27"), (17, 0, "2026-11-27"), (17, 1, "2026-11-26")] {
            let result = try calculate(
                tasks: [task(taskID, hour: hour, minute: minute)], records: records([key]),
                now: "2026-11-27T06:00:00Z", from: "2026-11-27T05:00:00Z", through: "2026-11-27T23:59:00Z"
            )
            #expect(result.days.map(\.period.key) == ["2026-11-27"])
            #expect(result.days.map(\.isAchieved) == [true])
            let wrongKey = key == "2026-11-27" ? "2026-11-26" : "2026-11-27"
            let missing = try calculate(
                tasks: [task(taskID, hour: hour, minute: minute)], records: records([wrongKey]),
                now: "2026-11-27T06:00:00Z", from: "2026-11-27T05:00:00Z", through: "2026-11-27T23:59:00Z"
            )
            #expect(missing.days.map(\.isAchieved) == [false])
        }
    }

    @Test func incompleteTodayPreservesYesterdayStreak() throws {
        let result = try calculate(tasks: [task(taskID)], records: records(["2026-11-26", "2026-11-27", "2026-11-28"]))
        #expect(result.days.map(\.isAchieved) == [false, true, true, true, false])
        #expect(result.currentStreak == 3)
        #expect(result.longestStreak == 3)
    }

    @Test func completedTodayExtendsStreak() throws {
        let result = try calculate(tasks: [task(taskID)], records: records(["2026-11-27", "2026-11-28", "2026-11-29"]))
        #expect(result.currentStreak == 3)
        #expect(result.longestStreak == 3)
    }

    @Test func noEnabledTasksNeverAchievesADay() throws {
        for tasks in [[], [task(taskID, enabled: false)]] {
            let result = try calculate(tasks: tasks, records: records(["2026-11-28", "2026-11-29"]))
            #expect(result.days.count == 5)
            #expect(result.days.allSatisfy { !$0.isAchieved })
            #expect(result.currentStreak == 0)
            #expect(result.longestStreak == 0)
        }
    }

    @Test func disablingTaskRecalculatesPastWithoutChangingRecords() throws {
        let completions = records(["2026-11-28"])
        let original = completions
        let enabled = try calculate(tasks: [task(taskID), task(otherID)], records: completions)
        let disabled = try calculate(tasks: [task(taskID), task(otherID, enabled: false)], records: completions)
        #expect(enabled.currentStreak == 0)
        #expect(disabled.currentStreak == 1)
        #expect(disabled.days[3].isAchieved)
        #expect(completions == original)
    }

    @Test func gapBreaksCurrentAndLongestRuns() throws {
        let result = try calculate(tasks: [task(taskID)], records: records(["2026-11-25", "2026-11-26", "2026-11-28"]))
        #expect(result.days.map(\.isAchieved) == [true, true, false, true, false])
        #expect(result.currentStreak == 1)
        #expect(result.longestStreak == 2)
    }

    @Test func streakExpiresAfterAnotherUnfinishedGameDay() throws {
        let completions = records(["2026-11-28"])
        for now in ["2026-11-29T04:59:59Z", "2026-11-29T05:00:00Z"] {
            let result = try calculate(tasks: [task(taskID)], records: completions, now: now)
            #expect(result.currentStreak == 1)
        }
        let expired = try calculate(tasks: [task(taskID)], records: completions, now: "2026-11-30T05:00:00Z")
        #expect(expired.currentStreak == 0)
    }

    @Test func longestIsLimitedToRangeWhileCurrentUsesActualToday() throws {
        let result = try calculate(
            tasks: [task(taskID)], records: records(["2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28"]),
            through: "2026-11-26T05:00:00Z"
        )
        #expect(result.days.map(\.period.key) == ["2026-11-25", "2026-11-26"])
        #expect(result.currentStreak == 4)
        #expect(result.longestStreak == 2)
    }

    @Test func springShortDayUsesActualMidpoint() throws {
        // 23時間の日の中点は地方時12:30。13時タスクの対応期間は前日から始まる。
        let result = try calculate(
            tasks: [task(taskID, hour: 13)], records: records(["2026-03-07"]),
            now: "2026-03-08T18:00:00Z", from: "2026-03-08T05:00:00Z", through: "2026-03-08T18:00:00Z",
            gameHour: 0, zone: "America/New_York"
        )
        #expect(result.days.map(\.period.key) == ["2026-03-08"])
        #expect(result.days[0].period.end.timeIntervalSince(result.days[0].period.start) == 23 * 3600)
        #expect(result.days[0].isAchieved)
        #expect(result.currentStreak == 1)
    }

    @Test func autumnLongDayUsesActualMidpoint() throws {
        // 25時間の日の中点は地方時11:30。11:15タスクは当日の期間に属する。
        let result = try calculate(
            tasks: [task(taskID, hour: 11, minute: 15)], records: records(["2026-11-01"]),
            now: "2026-11-01T18:00:00Z", from: "2026-11-01T04:00:00Z", through: "2026-11-01T18:00:00Z",
            gameHour: 0, zone: "America/New_York"
        )
        #expect(result.days.map(\.period.key) == ["2026-11-01"])
        #expect(result.days[0].period.end.timeIntervalSince(result.days[0].period.start) == 25 * 3600)
        #expect(result.days[0].isAchieved)
        #expect(result.currentStreak == 1)
    }

    @Test func consecutiveDaysAcrossDaylightSavingTransitions() throws {
        for (keys, now, from, duration) in [
            (["2026-03-06", "2026-03-07", "2026-03-08", "2026-03-09"],
             "2026-03-09T18:00:00Z", "2026-03-06T05:00:00Z", 23.0),
            (["2026-10-30", "2026-10-31", "2026-11-01", "2026-11-02"],
             "2026-11-02T18:00:00Z", "2026-10-30T04:00:00Z", 25.0)
        ] {
            let result = try calculate(
                tasks: [task(taskID, hour: 0)], records: records(keys),
                now: now, from: from, through: now, gameHour: 0, zone: "America/New_York"
            )
            #expect(result.days.map(\.period.key) == keys)
            let allAchieved = result.days.allSatisfy(\.isAchieved)
            #expect(allAchieved)
            #expect(result.days[2].period.end.timeIntervalSince(result.days[2].period.start) == duration * 3600)
            #expect(result.currentStreak == 4)
            #expect(result.longestStreak == 4)
        }
    }

    @Test func unrelatedAndDuplicateRecordsDoNotCompleteMissingTask() throws {
        let completions = records(["2026-11-28", "2026-11-28"])
            + records(["2026-11-27"], id: otherID)
        let result = try calculate(tasks: [task(taskID), task(otherID)], records: completions)
        #expect(result.days.allSatisfy { !$0.isAchieved })
        #expect(result.currentStreak == 0)
    }
}
