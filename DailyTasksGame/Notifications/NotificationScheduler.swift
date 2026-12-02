import AppCore
import Foundation
import OSLog
import UserNotifications

@MainActor
protocol NotificationCenterClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func removeAllPendingRequests()
    func add(_ request: UNNotificationRequest) async throws
}

@MainActor
struct SystemNotificationCenterClient: NotificationCenterClient {
    private let center = UNUserNotificationCenter.current()

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func removeAllPendingRequests() {
        center.removeAllPendingNotificationRequests()
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}

@MainActor
struct NotificationScheduler {
    let center: any NotificationCenterClient
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "DailyTasksGame", category: "NotificationScheduler")

    func refresh(
        settings: NotificationSettingsStore,
        games: () throws -> [NotificationScheduleCalculator.Game],
        now: () -> Date = { .now },
        calendar: Calendar = Calendar(identifier: .gregorian),
        timeZone: TimeZone = .current
    ) async {
        guard settings.isEnabled, await center.authorizationStatus() == .authorized, settings.isEnabled else {
            center.removeAllPendingRequests()
            return
        }

        let inputs: [NotificationScheduleCalculator.Game]
        do {
            inputs = try games()
        } catch {
            logger.error("通知予定の計算に必要なデータを読み込めませんでした: \(error.localizedDescription)")
            return
        }

        let leadTime = settings.leadTimeMinutes
        let schedules = NotificationScheduleCalculator.schedules(
            games: inputs, leadTimeMinutes: leadTime, now: now(), calendar: calendar, timeZone: timeZone
        )
        let resets = Dictionary(inputs.map { ($0.id, $0.dailyReset) }, uniquingKeysWith: { first, _ in first })

        center.removeAllPendingRequests()
        for schedule in schedules {
            guard let reset = resets[schedule.gameID] else { continue }
            // 発火時刻から日次終了境界を求め、その直前のゲーム日を識別子に含める。
            let beforeEnd = schedule.fireDate.addingTimeInterval(TimeInterval(leadTime) * 60 - 1)
            guard let day = GameDayCalculator.period(
                now: beforeEnd, resetWeekday: nil, reset: reset, calendar: calendar, timeZone: timeZone
            ) else { continue }
            guard schedule.fireDate > now() else { continue }

            let content = UNMutableNotificationContent()
            content.title = schedule.gameName
            content.body = "デイリー残り\(schedule.dailyRemaining)件、ウィークリー残り\(schedule.weeklyRemaining)件"

            // 確定した発火日時を UTC で登録し、夏時間の重複時刻でも同じ瞬間を指定する。
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = .gmt
            var components = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: schedule.fireDate)
            components.calendar = utc
            components.timeZone = utc.timeZone
            let request = UNNotificationRequest(
                identifier: "game.\(schedule.gameID.uuidString).\(day.key)",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
            } catch {
                logger.error("通知を登録できませんでした: \(error.localizedDescription)")
            }
        }
    }
}
