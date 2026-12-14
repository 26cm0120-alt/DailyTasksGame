import AppCore
import Foundation
import SwiftData

@Model
final class Game {
    var id: UUID
    var name: String
    var resetTime: ResetTime
    var weeklyResetWeekday: Int
    var weeklyResetTime: ResetTime
    var isActive: Bool
    // 既存ストアでは従来と同じ通知条件を維持する。
    var notificationsEnabled: Bool = true
    var sortOrder: Int
    var note: String
    // 旧ストアから追加される属性の既定値にも使う。
    var colorPaletteIndex: Int = 0
    // 旧ストアからの移行時も画像なしとして扱う。
    var imageFileName: String? = nil

    // 削除の連鎖に必要な、TaskItem.game の逆参照。
    @Relationship(deleteRule: .cascade, inverse: \TaskItem.game)
    var tasks: [TaskItem] = []

    // 画像の記録もゲーム削除時に連鎖削除する。実ファイルは保存成功後に削除する。
    @Relationship(deleteRule: .cascade, inverse: \GameImageRecord.game)
    var imageRecords: [GameImageRecord] = []

    init(
        name: String,
        sortOrder: Int,
        resetTime: ResetTime = ResetTime(hour: 5, minute: 0),
        weeklyResetWeekday: Int = 2,
        weeklyResetTime: ResetTime? = nil,
        isActive: Bool = true,
        notificationsEnabled: Bool = true,
        note: String = "",
        colorPaletteIndex: Int = 0
    ) throws {
        try validateModelName(name)
        precondition((1...7).contains(weeklyResetWeekday))
        self.id = UUID()
        self.name = name
        self.resetTime = resetTime
        self.weeklyResetWeekday = weeklyResetWeekday
        // 初期化後は独立した値として保持し、日次の変更には追従させない。
        self.weeklyResetTime = weeklyResetTime ?? resetTime
        self.isActive = isActive
        self.notificationsEnabled = notificationsEnabled
        self.sortOrder = sortOrder
        self.note = note
        self.colorPaletteIndex = GameColorPalette.clampedIndex(colorPaletteIndex)
    }
}
