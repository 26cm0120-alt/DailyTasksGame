import AppCore
import Foundation
import SwiftData

enum TaskCompletion {
    enum Change {
        case complete
        case cancel
        case toggle
    }

    enum CompletionError: LocalizedError {
        case periodUnavailable

        var errorDescription: String? { "現在の期間を判定できませんでした。" }
    }

    static func periods(
        for game: Game, now: Date, timeZone: TimeZone = .autoupdatingCurrent
    ) -> GameDayCalculator.Periods? {
        GameDayCalculator.periods(
            now: now,
            dailyReset: .init(hour: game.resetTime.hour, minute: game.resetTime.minute),
            weeklyResetWeekday: game.weeklyResetWeekday,
            weeklyReset: .init(hour: game.weeklyResetTime.hour, minute: game.weeklyResetTime.minute),
            calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )
    }

    static func periodKey(for kind: TaskKind, in periods: GameDayCalculator.Periods?) -> String? {
        switch kind {
        case .daily: periods?.daily.key
        case .weekly: periods?.weekly.key
        }
    }

    static func isCompleted(in records: [CompletionRecord], periodKey: String?) -> Bool {
        guard let periodKey else { return false }
        return records.contains { $0.periodKey == periodKey }
    }

    // 実効設定の解決はここに集約する。不完全な週次個別設定は判定不能として扱う。
    static func effectiveReset(for task: TaskItem) -> (time: ResetTime, weekday: Int?)? {
        if let time = task.customResetTime {
            if task.kind == .weekly {
                guard let weekday = task.customResetWeekday, (1...7).contains(weekday) else { return nil }
                return (time, weekday)
            }
            return (time, nil)
        }
        return task.kind == .daily
            ? (task.game.resetTime, nil)
            : (task.game.weeklyResetTime, task.game.weeklyResetWeekday)
    }

    static func period(
        for task: TaskItem, now: Date, timeZone: TimeZone = .autoupdatingCurrent
    ) -> GameDayCalculator.Period? {
        guard let reset = effectiveReset(for: task) else { return nil }
        return GameDayCalculator.period(
            now: now, resetWeekday: reset.weekday,
            reset: .init(hour: reset.time.hour, minute: reset.time.minute),
            calendar: Calendar(identifier: .gregorian), timeZone: timeZone
        )
    }

    static func apply(
        _ change: Change, to task: TaskItem, context: ModelContext,
        now: Date = .now, timeZone: TimeZone = .autoupdatingCurrent
    ) throws {
        guard let key = period(for: task, now: now, timeZone: timeZone)?.key else {
            throw CompletionError.periodUnavailable
        }

        try apply(change, to: task, periodKey: key, context: context, now: now)
    }

    static func toggleDisplayedPeriod(
        _ displayedKey: String?, for task: TaskItem, context: ModelContext,
        now: Date, timeZone: TimeZone = .autoupdatingCurrent
    ) throws {
        let periods = periods(for: task.game, now: now, timeZone: timeZone)
        let currentKey = periodKey(for: task.kind, in: periods)
        // 境界とタップが重なったら、画面の更新を優先して記録を変更しない。
        guard displayedKey == currentKey else { return }
        guard let displayedKey else { throw CompletionError.periodUnavailable }
        try apply(.toggle, to: task, periodKey: displayedKey, context: context, now: now)
    }

    // タスクごとの境界を照合し、完了状態の変更を保存できたときだけ true を返す。
    @discardableResult
    static func toggleDisplayedTaskPeriod(
        _ displayedKey: String?, for task: TaskItem, context: ModelContext,
        now: Date, timeZone: TimeZone = .autoupdatingCurrent
    ) throws -> Bool {
        let currentKey = period(for: task, now: now, timeZone: timeZone)?.key
        guard displayedKey == currentKey else { return false }
        guard let displayedKey else { throw CompletionError.periodUnavailable }
        return try apply(.toggle, to: task, periodKey: displayedKey, context: context, now: now)
    }

    @discardableResult
    private static func apply(
        _ change: Change, to task: TaskItem, periodKey key: String, context: ModelContext, now: Date
    ) throws -> Bool {
        let taskID = task.id
        let matching = try context.fetch(FetchDescriptor<CompletionRecord>(
            predicate: #Predicate { $0.task.id == taskID && $0.periodKey == key }
        ))
        let shouldComplete = change == .complete || (change == .toggle && matching.isEmpty)
        if shouldComplete {
            guard matching.isEmpty else { return false }
            context.insert(CompletionRecord(task: task, periodKey: key, completedAt: now))
        } else {
            guard !matching.isEmpty else { return false }
            matching.forEach { context.delete($0) }
        }

        do {
            try context.save()
            return true
        } catch {
            // 永続化できなかった挿入・削除を元に戻す。
            context.rollback()
            throw error
        }
    }
}
