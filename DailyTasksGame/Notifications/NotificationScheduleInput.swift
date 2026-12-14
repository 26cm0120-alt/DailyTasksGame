import AppCore

@MainActor
enum NotificationScheduleInput {
    static func game(_ model: Game) -> NotificationScheduleCalculator.Game {
        .init(
            id: model.id, name: model.name, isActive: model.isActive,
            notificationsEnabled: model.notificationsEnabled,
            dailyReset: .init(hour: model.resetTime.hour, minute: model.resetTime.minute),
            tasks: model.tasks.compactMap(task)
        )
    }

    static func task(_ model: TaskItem) -> NotificationScheduleCalculator.Task? {
        guard let reset = TaskCompletion.effectiveReset(for: model) else { return nil }
        let time = GameDayCalculator.ResetTime(hour: reset.time.hour, minute: reset.time.minute)
        let recurrence: NotificationScheduleCalculator.Task.Recurrence
        if let weekday = reset.weekday {
            recurrence = .weekly(weekday: weekday, reset: time)
        } else {
            recurrence = .daily(time)
        }
        return .init(
            recurrence: recurrence, isEnabled: model.isEnabled,
            completedPeriodKeys: Set(model.completionRecords.map(\.periodKey))
        )
    }
}
