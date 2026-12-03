import SwiftData

@MainActor
enum TaskDataRefresh {
    // 呼び出し元で保存が成功した後に、通知とウィジェットの更新を要求する。
    static func afterSave(context: ModelContext) {
        WidgetTimelineRefresh.request()
        NotificationRefreshCoordinator.shared.requestRefresh(context: context)
    }
}
