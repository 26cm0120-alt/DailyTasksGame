import Foundation
import OSLog
import UserNotifications

@MainActor
enum NotificationAuthorization {
    enum State {
        case authorized
        case notDetermined
        case denied
        case unavailable
    }

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "DailyTasksGame", category: "NotificationAuthorization"
    )

    static func status() async -> State {
        switch await SystemNotificationCenterClient().authorizationStatus() {
        case .authorized: .authorized
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .unavailable
        }
    }

    static func request() async -> State {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("通知の許可をリクエストできませんでした: \(error.localizedDescription)")
        }
        // 戻り値だけで判断せず、設定アプリへの案内に使う許可状態も取得する。
        return await status()
    }
}
