import Foundation

public enum NotificationScheduleCalculator {
    public struct Game: Sendable {
        public let id: UUID
        public let name: String
        public let isActive: Bool
        public let notificationsEnabled: Bool
        public let dailyReset: GameDayCalculator.ResetTime
        public let tasks: [Task]

        public init(
            id: UUID, name: String, isActive: Bool, notificationsEnabled: Bool = true,
            dailyReset: GameDayCalculator.ResetTime, tasks: [Task]
        ) {
            self.id = id
            self.name = name
            self.isActive = isActive
            self.notificationsEnabled = notificationsEnabled
            self.dailyReset = dailyReset
            self.tasks = tasks
        }
    }

    public struct Task: Sendable {
        public enum Recurrence: Sendable {
            case daily(GameDayCalculator.ResetTime)
            case weekly(weekday: Int, reset: GameDayCalculator.ResetTime)
        }

        public let recurrence: Recurrence
        public let isEnabled: Bool
        public let completedPeriodKeys: Set<String>

        public init(recurrence: Recurrence, isEnabled: Bool, completedPeriodKeys: Set<String>) {
            self.recurrence = recurrence
            self.isEnabled = isEnabled
            self.completedPeriodKeys = completedPeriodKeys
        }
    }

    public struct Schedule: Equatable, Sendable {
        public let gameID: UUID
        public let gameName: String
        public let fireDate: Date
        public let dailyRemaining: Int
        public let weeklyRemaining: Int
    }

    public static func schedules(
        games: [Game], leadTimeMinutes: Int, now: Date, calendar: Calendar, timeZone: TimeZone
    ) -> [Schedule] {
        let leadTime = TimeInterval(leadTimeMinutes) * 60

        func period(
            at date: Date, reset: GameDayCalculator.ResetTime, weekday: Int? = nil
        ) -> GameDayCalculator.Period? {
            GameDayCalculator.period(
                now: date, resetWeekday: weekday, reset: reset, calendar: calendar, timeZone: timeZone
            )
        }

        var schedules: [Schedule] = []
        for game in games where game.isActive && game.notificationsEnabled {
            let tasks = game.tasks.filter(\.isEnabled)
            // リードタイム分だけ進めた時刻のゲーム日が、発火が未来になる最初のゲーム日。
            var day = period(at: now.addingTimeInterval(leadTime), reset: game.dailyReset)
            for _ in 0..<3 {
                guard let current = day else { break }
                let next = period(at: current.end, reset: game.dailyReset)
                day = next
                let fireDate = current.end.addingTimeInterval(-leadTime)
                guard fireDate > now else { continue }

                let midpoint = current.start.addingTimeInterval(current.end.timeIntervalSince(current.start) / 2)
                var dailyRemaining = 0
                var weeklyRemaining = 0
                for task in tasks {
                    switch task.recurrence {
                    case .daily(let reset):
                        let taskPeriod = period(at: midpoint, reset: reset)
                        // 期間を取得できない場合は仕様書 §9 に従い未完了として扱う。
                        if taskPeriod.map({ task.completedPeriodKeys.contains($0.key) }) != true {
                            dailyRemaining += 1
                        }
                    case .weekly(let weekday, let reset):
                        // 発火時刻が属する週次期間を使い、次の発火が締切以降なら締切当日。
                        guard let weekly = period(at: fireDate, reset: reset, weekday: weekday),
                              let nextFireDate = next?.end.addingTimeInterval(-leadTime),
                              nextFireDate >= weekly.end,
                              !task.completedPeriodKeys.contains(weekly.key)
                        else { continue }
                        weeklyRemaining += 1
                    }
                }

                if dailyRemaining > 0 || weeklyRemaining > 0 {
                    schedules.append(Schedule(
                        gameID: game.id, gameName: game.name, fireDate: fireDate,
                        dailyRemaining: dailyRemaining, weeklyRemaining: weeklyRemaining
                    ))
                }
            }
        }
        return schedules
    }
}
