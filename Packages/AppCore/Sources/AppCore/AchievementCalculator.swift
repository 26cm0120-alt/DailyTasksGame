import Foundation

public enum AchievementCalculator {
    // 呼び出し元で解決した実効リセットを受け取る。週次タスクは渡さない。
    public struct DailyTask: Equatable, Sendable {
        public let id: UUID
        public let reset: GameDayCalculator.ResetTime
        public let isEnabled: Bool

        public init(id: UUID, reset: GameDayCalculator.ResetTime, isEnabled: Bool) {
            self.id = id
            self.reset = reset
            self.isEnabled = isEnabled
        }
    }

    public struct Completion: Hashable, Sendable {
        public let taskID: UUID
        public let periodKey: String

        public init(taskID: UUID, periodKey: String) {
            self.taskID = taskID
            self.periodKey = periodKey
        }
    }

    public struct DayAchievement: Equatable, Sendable {
        public let period: GameDayCalculator.Period
        public let isAchieved: Bool
    }

    public struct Result: Equatable, Sendable {
        // 評価範囲内の日別結果は古い順。未来のゲーム日は含めない。
        public let days: [DayAchievement]
        public let currentStreak: Int
        public let longestStreak: Int
    }

    // 範囲の両端が属するゲーム日を含む。現在ストリークは表示範囲に依存させず、
    // 最長ストリークだけを評価範囲内で求める。日付計算不能時はnilを返す。
    public static func calculate(
        gameReset: GameDayCalculator.ResetTime,
        tasks: [DailyTask],
        completions: [Completion],
        now: Date,
        gameDays: ClosedRange<Date>,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> Result? {
        let enabledTasks = tasks.filter(\.isEnabled)
        let records = Set(completions)
        func gameDay(at date: Date) -> GameDayCalculator.Period? {
            GameDayCalculator.period(
                now: date, resetWeekday: nil, reset: gameReset,
                calendar: calendar, timeZone: timeZone
            )
        }
        func achievement(in day: GameDayCalculator.Period) -> Bool? {
            guard !enabledTasks.isEmpty else { return false }
            // 夏時間の日も、実際の開始・終了間の中点を使う（固定の12時間は足さない）。
            let midpoint = day.start.addingTimeInterval(day.end.timeIntervalSince(day.start) / 2)
            for task in enabledTasks {
                guard let taskPeriod = GameDayCalculator.period(
                    now: midpoint, resetWeekday: nil, reset: task.reset,
                    calendar: calendar, timeZone: timeZone
                ) else { return nil }
                if !records.contains(Completion(taskID: task.id, periodKey: taskPeriod.key)) {
                    return false
                }
            }
            return true
        }
        guard let today = gameDay(at: now),
              var day = gameDay(at: gameDays.lowerBound),
              let lastDay = gameDay(at: gameDays.upperBound)
        else { return nil }

        var days: [DayAchievement] = []
        var run = 0
        var longest = 0
        while day.start <= min(lastDay.start, today.start) {
            guard let achieved = achievement(in: day) else { return nil }
            days.append(DayAchievement(period: day, isAchieved: achieved))
            run = achieved ? run + 1 : 0
            longest = max(longest, run)
            if day.start == lastDay.start || day.start == today.start { break }
            guard let next = gameDay(at: day.end), next.start == day.end,
                  next.start > day.start else { return nil }
            day = next
        }

        guard let todayAchieved = achievement(in: today) else { return nil }
        var current = todayAchieved ? 1 : 0
        var cursor = today
        // 今日の期間が終わるまでは、今日が未達成でも昨日までの連続を保持する。
        while true {
            guard let previous = gameDay(at: cursor.start.addingTimeInterval(-1)),
                  previous.end == cursor.start, previous.start < cursor.start,
                  let achieved = achievement(in: previous)
            else { return nil }
            if !achieved { break }
            current += 1
            cursor = previous
        }
        return Result(days: days, currentStreak: current, longestStreak: longest)
    }
}
