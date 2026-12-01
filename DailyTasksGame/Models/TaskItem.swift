import Foundation
import SwiftData

@Model
final class TaskItem {
    var id: UUID
    var game: Game
    var title: String
    var kind: TaskKind
    var isEnabled: Bool
    var sortOrder: Int
    // 既存ストアではnilとなり、ゲームの設定を引き継ぐ。
    var customResetWeekday: Int? = nil
    var customResetTime: ResetTime? = nil

    // 削除の連鎖に必要な、CompletionRecord.task の逆参照。
    @Relationship(deleteRule: .cascade, inverse: \CompletionRecord.task)
    var completionRecords: [CompletionRecord] = []

    init(
        title: String,
        game: Game,
        sortOrder: Int,
        kind: TaskKind = .daily,
        isEnabled: Bool = true
    ) throws {
        try validateModelName(title)
        self.id = UUID()
        self.game = game
        self.title = title
        self.kind = kind
        self.isEnabled = isEnabled
        self.sortOrder = sortOrder
    }

    // 週次の個別設定は、曜日と時刻を常に組で保存する。
    func setCustomReset(time: ResetTime?, weekday: Int?) {
        if let time {
            if kind == .weekly {
                precondition(weekday.map { (1...7).contains($0) } == true)
            }
            customResetTime = time
            customResetWeekday = kind == .weekly ? weekday : nil
        } else {
            customResetTime = nil
            customResetWeekday = nil
        }
    }

    func changeKind(to newKind: TaskKind, context: ModelContext) {
        guard kind != newKind else { return }
        completionRecords.forEach(context.delete)
        setCustomReset(time: nil, weekday: nil)
        kind = newKind
    }
}
