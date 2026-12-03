import Foundation

public enum WeeklyAchievementCalculator {
    public struct Week: Equatable, Sendable {
        public let startDate: Date
        // 終了日は日曜日の開始時刻。表示する日付の範囲には両端を含む。
        public let endDate: Date
        public let completedTaskCount: Int
        public let requiredTaskCount: Int
        public let isCurrentWeek: Bool

        // 対象なしは nil。対象があり完了が0件なら 0。
        public var achievementRate: Double? {
            guard requiredTaskCount > 0 else { return nil }
            return Double(completedTaskCount) / Double(requiredTaskCount)
        }
    }

    // 呼び出し元が集計対象とするゲーム日を渡す。gameID が nil の場合は全入力を合算する。
    public static func calculate(
        daysByGame: [UUID: [AchievementCalculator.DayAchievement]],
        gameID: UUID? = nil,
        now: Date,
        timeZone: TimeZone
    ) -> [Week]? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        guard let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now),
              let oldestDate = calendar.date(byAdding: .weekOfYear, value: -3, to: now),
              let oldestWeek = calendar.dateInterval(of: .weekOfYear, for: oldestDate)
        else { return nil }

        var countsByWeek: [Date: (completed: Int, required: Int)] = [:]
        for (id, days) in daysByGame where gameID == nil || id == gameID {
            for day in days where day.period.start >= oldestWeek.start && day.period.start <= now {
                guard let week = calendar.dateInterval(of: .weekOfYear, for: day.period.start) else { return nil }
                countsByWeek[week.start, default: (0, 0)].completed += day.completedTaskCount
                countsByWeek[week.start, default: (0, 0)].required += day.requiredTaskCount
            }
        }

        var weeks: [Week] = []
        var start = oldestWeek.start
        for _ in 0..<4 {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: start),
                  let sunday = calendar.date(byAdding: .day, value: -1, to: week.end)
            else { return nil }
            let counts = countsByWeek[start, default: (0, 0)]
            weeks.append(Week(
                startDate: start, endDate: calendar.startOfDay(for: sunday),
                completedTaskCount: counts.completed, requiredTaskCount: counts.required,
                isCurrentWeek: start == currentWeek.start
            ))
            start = week.end
        }
        return weeks
    }
}
