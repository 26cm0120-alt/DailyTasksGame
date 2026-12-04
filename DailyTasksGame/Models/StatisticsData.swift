import AppCore
import Foundation

enum StatisticsData {
    static func weeks(
        games: [Game], tasks: [TaskItem], records: [CompletionRecord],
        gameID: UUID?, now: Date, timeZone: TimeZone
    ) -> [WeeklyAchievementCalculator.Week]? {
        guard let range = WeeklyAchievementCalculator.calculate(
            daysByGame: [:], now: now, timeZone: timeZone
        ), let start = range.first?.startDate else { return nil }

        let calendar = Calendar(identifier: .gregorian)
        let tasksByGame = Dictionary(grouping: tasks, by: { $0.game.id })
        let recordsByGame = Dictionary(grouping: records, by: { $0.task.game.id })
        var daysByGame: [UUID: [AchievementCalculator.DayAchievement]] = [:]
        for game in games where gameID == nil || game.id == gameID {
            guard let input = GameDetailData.inputs(
                game: game, tasks: tasksByGame[game.id, default: []],
                records: recordsByGame[game.id, default: []]
            ), let result = AchievementCalculator.calculate(
                gameReset: input.reset, tasks: input.tasks, completions: input.completions,
                now: now, gameDays: start...now, calendar: calendar, timeZone: timeZone
            ) else { return nil }

            // 休止中も過去のゲーム日は集計する。末尾は現在のゲーム日。
            daysByGame[game.id] = game.isActive ? result.days : Array(result.days.dropLast())
        }
        return WeeklyAchievementCalculator.calculate(
            daysByGame: daysByGame, gameID: gameID, now: now, timeZone: timeZone
        )
    }

    static func nextRefresh(games: [Game], now: Date, timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let resets = games.compactMap { game in
            GameDayCalculator.period(
                now: now, resetWeekday: nil,
                reset: .init(hour: game.resetTime.hour, minute: game.resetTime.minute),
                calendar: calendar, timeZone: timeZone
            )?.end
        }
        let nextMidnight = calendar.dateInterval(of: .day, for: now)?.end
        return (resets + [nextMidnight].compactMap { $0 }).min()
    }
}
