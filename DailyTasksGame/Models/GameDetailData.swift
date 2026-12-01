import AppCore
import Foundation

enum GameDetailData {
    enum DayState: String {
        case achieved = "達成"
        case partial = "一部完了"
        case unachieved = "未達成"
        case future = "未来日・判定対象外"
        case unavailable = "判定不能"
    }

    struct Inputs {
        let reset: GameDayCalculator.ResetTime
        let tasks: [AchievementCalculator.DailyTask]
        let completions: [AchievementCalculator.Completion]
    }

    struct CalendarDay: Identifiable {
        let date: Date
        let key: String
        let number: Int
        let state: DayState
        var id: Date { date }
    }

    struct Snapshot {
        let month: Date
        let title: String
        let leadingEmptyCount: Int
        let days: [CalendarDay]
        let result: AchievementCalculator.Result?
    }

    static func inputs(game: Game, tasks: [TaskItem], records: [CompletionRecord]) -> Inputs? {
        let daily = tasks.filter { $0.game.id == game.id && $0.kind == .daily && $0.isEnabled }
        var values: [AchievementCalculator.DailyTask] = []
        for task in daily {
            guard let reset = TaskCompletion.effectiveReset(for: task) else { return nil }
            values.append(.init(id: task.id, reset: .init(hour: reset.time.hour, minute: reset.time.minute),
                                isEnabled: task.isEnabled))
        }
        let ids = Set(values.map(\.id))
        return Inputs(
            reset: .init(hour: game.resetTime.hour, minute: game.resetTime.minute),
            tasks: values,
            completions: records.filter { ids.contains($0.task.id) }
                .map { .init(taskID: $0.task.id, periodKey: $0.periodKey) }
        )
    }

    static func state(
        achievement: AchievementCalculator.DayAchievement?, gameDayStart: Date, todayStart: Date
    ) -> DayState {
        if gameDayStart > todayStart { return .future }
        guard let achievement else { return .unavailable }
        if achievement.isAchieved { return .achieved }
        if achievement.completedTaskCount > 0 && achievement.completedTaskCount < achievement.requiredTaskCount {
            return .partial
        }
        return .unachieved
    }

    static func snapshot(
        game: Game, tasks: [TaskItem], records: [CompletionRecord], now: Date,
        month: Date?, timeZone: TimeZone = .autoupdatingCurrent
    ) -> Snapshot? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let reset = GameDayCalculator.ResetTime(hour: game.resetTime.hour, minute: game.resetTime.minute)
        guard let today = GameDayCalculator.period(now: now, resetWeekday: nil, reset: reset,
                                                  calendar: calendar, timeZone: timeZone),
              let interval = calendar.dateInterval(of: .month, for: month ?? today.start),
              let count = calendar.range(of: .day, in: .month, for: interval.start)
        else { return nil }

        var periods: [(date: Date, period: GameDayCalculator.Period)] = []
        for offset in 0..<count.count {
            guard let date = calendar.date(byAdding: .day, value: offset, to: interval.start),
                  let nextDate = calendar.date(byAdding: .day, value: 1, to: date),
                  // 暦日の最後の瞬間なら、その暦日から始まるゲーム日の期間を取得できる。
                  let period = GameDayCalculator.period(
                    now: nextDate.addingTimeInterval(-1), resetWeekday: nil, reset: reset,
                    calendar: calendar, timeZone: timeZone
                  ) else { return nil }
            periods.append((date, period))
        }
        guard let first = periods.first, let last = periods.last else { return nil }
        let input = inputs(game: game, tasks: tasks, records: records)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        // 最長ストリークは表示月で切らず、現在の対象タスクの最古の記録まで含める。
        // 個別リセットの時刻差を考慮して開始を1暦日前へ広げる。
        let earliest = input?.completions.compactMap { formatter.date(from: $0.periodKey) }.min()
        let historyStart = earliest.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) } ?? today.start
        let result = input.flatMap {
            AchievementCalculator.calculate(
                gameReset: $0.reset, tasks: $0.tasks, completions: $0.completions, now: now,
                gameDays: min(first.period.start, historyStart)...max(last.period.start, today.start),
                calendar: calendar, timeZone: timeZone
            )
        }
        let byKey = Dictionary(uniqueKeysWithValues: (result?.days ?? []).map { ($0.period.key, $0) })
        let days = periods.map { item in
            CalendarDay(date: item.date, key: item.period.key, number: calendar.component(.day, from: item.date),
                        state: state(achievement: byKey[item.period.key], gameDayStart: item.period.start,
                                     todayStart: today.start))
        }
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "yyyy年M月"
        return Snapshot(month: interval.start, title: formatter.string(from: interval.start),
                        leadingEmptyCount: calendar.component(.weekday, from: interval.start) - 1,
                        days: days, result: result)
    }

    static func resetLabel(for task: TaskItem) -> String? {
        guard let reset = TaskCompletion.effectiveReset(for: task) else { return nil }
        let time = String(format: "%02d:%02d", reset.time.hour, reset.time.minute)
        let label: String
        if let weekday = reset.weekday {
            label = "ウィークリー · \(["日曜", "月曜", "火曜", "水曜", "木曜", "金曜", "土曜"][weekday - 1]) \(time)"
        } else {
            label = "デイリー · \(time)"
        }
        return label + (task.customResetTime != nil ? "（個別）" : "")
    }
}
