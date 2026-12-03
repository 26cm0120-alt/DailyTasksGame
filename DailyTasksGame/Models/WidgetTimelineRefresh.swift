import WidgetKit

enum WidgetTimelineRefresh {
    static let kind = "DailyTasksWidget"

    static func request() {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}
