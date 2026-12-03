import AppCore
import Foundation
import SwiftData

@MainActor
struct WidgetTaskSummary {
    struct Entry {
        let date: Date
        let summary: WidgetTaskSummary
    }

    struct GameRow: Identifiable {
        let id: UUID
        let name: String
        let colorPaletteIndex: Int
        let progress: TodayProgress
    }

    enum State {
        case noGames
        case noActiveGames
        case noTasks
        case complete
        case remaining
    }

    let state: State
    let remaining: Int
    let games: [GameRow]

    var visibleGames: ArraySlice<GameRow> { games.prefix(3) }
    var hiddenGameCount: Int { games.count - visibleGames.count }

    init(games: [Game], date: Date, timeZone: TimeZone) {
        let rows = games.sorted { $0.sortOrder < $1.sortOrder }.compactMap { game -> GameRow? in
            guard game.isActive else { return nil }
            let statuses: [TodayProgress.TaskStatus] = game.tasks.compactMap { task in
                guard task.isEnabled,
                      let period = TaskCompletion.period(for: task, now: date, timeZone: timeZone)
                else { return nil }
                return TaskCompletion.isCompleted(in: task.completionRecords, periodKey: period.key)
                    ? .completed : .pending
            }
            guard let progress = TodayProgress(isActive: game.isActive, tasks: statuses) else { return nil }
            return GameRow(id: game.id, name: game.name, colorPaletteIndex: game.colorPaletteIndex, progress: progress)
        }

        // 今日画面と同じく、完了ゲームは進行中のゲームの後ろに並べる。
        self.games = rows.filter { !$0.progress.isComplete } + rows.filter { $0.progress.isComplete }
        remaining = TodayProgress.totalRemaining(in: rows.map(\.progress))
        if games.isEmpty {
            state = .noGames
        } else if rows.isEmpty {
            state = .noActiveGames
        } else if rows.allSatisfy({ $0.progress.total == 0 }) {
            state = .noTasks
        } else {
            state = remaining == 0 ? .complete : .remaining
        }
    }

    static func timeline(games: [Game], now: Date, timeZone: TimeZone) -> [Entry] {
        let calendar = Calendar(identifier: .gregorian)
        // 24時間分を先に用意し、最後の境界で次のタイムラインを要求する。
        let horizon = now.addingTimeInterval(24 * 60 * 60)
        var boundaries: Set<Date> = []
        var firstBoundary: Date?
        for game in games where game.isActive {
            var resets = [(time: game.resetTime, weekday: nil as Int?),
                          (time: game.weeklyResetTime, weekday: Optional(game.weeklyResetWeekday))]
            resets += game.tasks.compactMap { task in
                guard task.isEnabled, task.customResetTime != nil else { return nil }
                return TaskCompletion.effectiveReset(for: task)
            }

            for reset in resets {
                var cursor = now
                let time = GameDayCalculator.ResetTime(hour: reset.time.hour, minute: reset.time.minute)
                while let end = GameDayCalculator.period(now: cursor, resetWeekday: reset.weekday, reset: time,
                                                         calendar: calendar, timeZone: timeZone)?.end,
                      end > cursor {
                    firstBoundary = min(firstBoundary ?? end, end)
                    guard end <= horizon else { break }
                    boundaries.insert(end)
                    cursor = end
                }
            }
        }
        if boundaries.isEmpty, let firstBoundary { boundaries.insert(firstBoundary) }
        return ([now] + boundaries.sorted()).map { date in
            Entry(date: date, summary: WidgetTaskSummary(games: games, date: date, timeZone: timeZone))
        }
    }
}
