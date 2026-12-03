import AppCore
import Foundation

enum DailyRecordsData {
    struct Entry {
        let periodKey: String?
        let state: GameDetailData.DayState
        let records: [GameImageRecord]
    }

    static func entry(game: Game, date: Date, now: Date, calendar: Calendar) -> Entry {
        let reference: Date
        if calendar.isDate(date, inSameDayAs: now) {
            reference = now
        } else if let day = calendar.dateInterval(of: .day, for: date) {
            // 詳細の月カレンダーと同じく、過去の暦日から始まるゲーム日を選ぶ。
            reference = day.end.addingTimeInterval(-1)
        } else {
            return Entry(periodKey: nil, state: .unavailable, records: [])
        }

        let reset = GameDayCalculator.ResetTime(hour: game.resetTime.hour, minute: game.resetTime.minute)
        guard let period = GameDayCalculator.period(
            now: reference, resetWeekday: nil, reset: reset,
            calendar: calendar, timeZone: calendar.timeZone
        ) else { return Entry(periodKey: nil, state: .unavailable, records: []) }

        let images = GameGalleryData.sorted(game.imageRecords.filter { $0.periodKey == period.key })
        let tasks = game.tasks
        let input = GameDetailData.inputs(game: game, tasks: tasks, records: tasks.flatMap(\.completionRecords))
        let result = input.flatMap {
            AchievementCalculator.calculate(
                gameReset: $0.reset, tasks: $0.tasks, completions: $0.completions, now: now,
                gameDays: period.start...period.start, calendar: calendar, timeZone: calendar.timeZone
            )
        }
        let state = GameDetailData.state(
            achievement: result?.days.first, gameDayStart: period.start, todayStart: now
        )
        return Entry(periodKey: period.key, state: state, records: images)
    }
}
