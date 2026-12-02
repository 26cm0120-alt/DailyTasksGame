import SwiftData

@MainActor
final class NotificationRefreshCoordinator {
    static let shared = NotificationRefreshCoordinator()

    private let scheduler = NotificationScheduler(center: SystemNotificationCenterClient())
    private var pendingContext: ModelContext?
    private var isRefreshing = false

    func requestRefresh(context: ModelContext) {
        pendingContext = context
        guard !isRefreshing else { return }

        // 取消と登録の処理を直列化し、処理中の変更は次の再計算にまとめる。
        isRefreshing = true
        Task {
            defer { isRefreshing = false }
            while let context = pendingContext {
                pendingContext = nil
                await scheduler.refresh(settings: NotificationSettingsStore(), games: {
                    try context.fetch(FetchDescriptor<Game>()).map(NotificationScheduleInput.game)
                })
            }
        }
    }
}
