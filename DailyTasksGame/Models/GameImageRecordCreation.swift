import AppCore
import Foundation
import SwiftData

enum GameImageRecordCreation {
    enum CreationError: LocalizedError {
        case invalidImageCount
        case cleanupFailed(String, String)

        var errorDescription: String? {
            switch self {
            case .invalidImageCount: "画像を1〜4枚選んでください。"
            case let .cleanupFailed(original, cleanup):
                "保存できませんでした。\(original)\n画像ファイルの後片付けにも失敗しました。\(cleanup)"
            }
        }
    }

    // 呼び出し時（保存時）のゲーム全体の日次期間を使う。タスク個別設定には依存しない。
    static func create(
        game: Game, images: [Data], memo: String, context: ModelContext,
        store: RecordImageStore = RecordImageStore(), now: Date = .now,
        timeZone: TimeZone = .autoupdatingCurrent,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> GameImageRecord {
        guard (1...4).contains(images.count) else { throw CreationError.invalidImageCount }
        guard let key = TaskCompletion.periods(for: game, now: now, timeZone: timeZone)?.daily.key else {
            throw TaskCompletion.CompletionError.periodUnavailable
        }
        var names: [String] = []
        var inserted = false
        do {
            for data in images { names.append(try store.save(data)) }
            let record = try GameImageRecord(
                game: game, periodKey: key, createdAt: now,
                memo: memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : memo,
                imageFileNames: names
            )
            context.insert(record)
            inserted = true
            try save(context)
            return record
        } catch {
            let original = error
            if inserted { context.rollback() }
            do { try store.delete(names) } catch {
                throw CreationError.cleanupFailed(original.localizedDescription, error.localizedDescription)
            }
            throw original
        }
    }
}
