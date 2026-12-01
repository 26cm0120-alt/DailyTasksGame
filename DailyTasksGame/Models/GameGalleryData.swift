import Foundation

// 保存モデルの整理と、既存の詳細画面の集計結果への対応づけだけを担う。
enum GameGalleryData {
    static func sorted(_ records: [GameImageRecord]) -> [GameImageRecord] {
        records.sorted {
            if $0.periodKey != $1.periodKey { return $0.periodKey > $1.periodKey }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    static func states(game: Game, imageRecords: [GameImageRecord], tasks: [TaskItem],
                       completions: [CompletionRecord], now: Date,
                       timeZone: TimeZone = .autoupdatingCurrent) -> [String: GameDetailData.DayState] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        var result: [String: GameDetailData.DayState] = [:]
        var months: [Date: GameDetailData.Snapshot] = [:]
        for key in Set(imageRecords.map(\.periodKey)) {
            guard let date = formatter.date(from: key), formatter.string(from: date) == key,
                  let month = calendar.dateInterval(of: .month, for: date)?.start else {
                result[key] = .unavailable
                continue
            }
            if months[month] == nil {
                months[month] = GameDetailData.snapshot(game: game, tasks: tasks, records: completions,
                                                       now: now, month: month, timeZone: timeZone)
            }
            result[key] = months[month]?.days.first { $0.key == key }?.state ?? .unavailable
        }
        return result
    }
}
