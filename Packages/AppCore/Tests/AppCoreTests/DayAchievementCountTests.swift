import Foundation
import Testing
import AppCore

struct DayAchievementCountTests {
    private let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let thirdID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    private let key = "2026-11-29"

    private func task(_ id: UUID, hour: Int = 5, enabled: Bool = true) -> AchievementCalculator.DailyTask {
        .init(id: id, reset: .init(hour: hour, minute: 0), isEnabled: enabled)
    }

    private var threeTasks: [AchievementCalculator.DailyTask] {
        [task(firstID), task(secondID), task(thirdID)]
    }

    private func completion(_ id: UUID, key: String? = nil) -> AchievementCalculator.Completion {
        .init(taskID: id, periodKey: key ?? self.key)
    }

    private func day(
        tasks: [AchievementCalculator.DailyTask], records: [AchievementCalculator.Completion]
    ) throws -> AchievementCalculator.DayAchievement {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-11-29T18:00:00Z"))
        let timeZone = try #require(TimeZone(identifier: "Etc/UTC"))
        let result = try #require(AchievementCalculator.calculate(
            gameReset: .init(hour: 5, minute: 0), tasks: tasks, completions: records,
            now: now, gameDays: now...now, calendar: Calendar(identifier: .gregorian), timeZone: timeZone
        ))
        #expect(result.days.count == 1)
        return try #require(result.days.first)
    }

    @Test func oneOfThreeIsPartial() throws {
        let result = try day(tasks: threeTasks, records: [completion(firstID)])
        #expect(result.completedTaskCount == 1)
        #expect(result.requiredTaskCount == 3)
        #expect(!result.isAchieved)
    }

    @Test func twoOfThreeArePartial() throws {
        let result = try day(tasks: threeTasks, records: [completion(firstID), completion(thirdID)])
        #expect(result.completedTaskCount == 2)
        #expect(result.requiredTaskCount == 3)
        #expect(!result.isAchieved)
    }

    @Test func allRequiredTasksAchieveTheDay() throws {
        let result = try day(tasks: threeTasks, records: [completion(firstID), completion(secondID), completion(thirdID)])
        #expect(result.completedTaskCount == 3)
        #expect(result.completedTaskCount == result.requiredTaskCount)
        #expect(result.isAchieved)
    }

    @Test func noRecordsIsNotPartialOrAchieved() throws {
        let result = try day(tasks: threeTasks, records: [])
        #expect(result.completedTaskCount == 0)
        #expect(result.requiredTaskCount == 3)
        #expect(!result.isAchieved)
    }

    @Test func zeroEnabledTasksHasZeroCounts() throws {
        for tasks in [[], [task(firstID, enabled: false)]] {
            let result = try day(tasks: tasks, records: [completion(firstID)])
            #expect(result.requiredTaskCount == 0)
            #expect(result.completedTaskCount == 0)
            #expect(!result.isAchieved)
        }
    }

    @Test func disabledTasksAreExcludedFromBothCounts() throws {
        for disabledRecords in [[], [completion(secondID)]] {
            let result = try day(
                tasks: [task(firstID), task(secondID, enabled: false)],
                records: [completion(firstID)] + disabledRecords
            )
            #expect(result.requiredTaskCount == 1)
            #expect(result.completedTaskCount == 1)
            #expect(result.isAchieved)
        }
    }

    @Test func mixedResetTimesCountOnlyMidpointPeriods() throws {
        // ゲーム日の中点17時に、4時タスクは当日、23時タスクは前日の期間に属する。
        let tasks = [task(firstID), task(secondID, hour: 4), task(thirdID, hour: 23)]
        let partial = try day(
            tasks: tasks, records: [completion(firstID), completion(secondID), completion(thirdID)]
        )
        #expect(partial.completedTaskCount == 2)
        #expect(partial.requiredTaskCount == 3)
        #expect(!partial.isAchieved)
        let complete = try day(
            tasks: tasks, records: [completion(firstID), completion(secondID), completion(thirdID, key: "2026-11-28")]
        )
        #expect(complete.completedTaskCount == 3)
        #expect(complete.requiredTaskCount == 3)
        #expect(complete.isAchieved)
    }

    @Test func duplicateAndUnrelatedRecordsDoNotInflateCounts() throws {
        let unrelatedID = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
        let result = try day(
            tasks: threeTasks,
            records: [completion(firstID), completion(firstID), completion(unrelatedID), completion(secondID, key: "2026-11-28")]
        )
        #expect(result.completedTaskCount == 1)
        #expect(result.requiredTaskCount == 3)
        #expect(!result.isAchieved)
    }
}
