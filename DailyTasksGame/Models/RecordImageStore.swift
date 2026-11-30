import Foundation
import SwiftData
import UIKit

// ゲーム画像と変換処理を共有し、記録画像の保存先と2048px上限だけを分ける。
struct RecordImageStore {
    private let store: GameImageStore

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("RecordImages", isDirectory: true)) {
        store = GameImageStore(directory: directory, maximumPixelSize: 2048)
    }

    // 選択中はメモリ上で縮小するだけで、ファイルは保存しない。
    func preparedData(_ data: Data) throws -> Data { try store.resizedData(data) }

    func save(_ data: Data) throws -> String { try store.save(data) }
    func load(_ name: String?) -> UIImage? { store.load(name) }

    func delete(_ names: [String]) throws {
        // 一部の削除に失敗しても、残りのファイルの削除は試す。
        var firstError: Error?
        for name in Set(names) {
            do { try store.delete(name) } catch { if firstError == nil { firstError = error } }
        }
        if let firstError { throw firstError }
    }

    static func fileNames(for game: Game) -> [String] {
        Array(Set(game.imageRecords.flatMap(\.imageFileNames))).sorted()
    }

    // 保存失敗は呼び出し側へ返し、ファイルを削除しない。
    func deleteAfterSaving(_ names: [String], save: () throws -> Void) throws -> String? {
        try save()
        do { try delete(names); return nil } catch { return error.localizedDescription }
    }

    static func deleteRecord(_ record: GameImageRecord, context: ModelContext,
                             store: RecordImageStore = RecordImageStore()) throws -> String? {
        let names = record.imageFileNames
        context.delete(record)
        do { return try store.deleteAfterSaving(names) { try context.save() } } catch {
            context.rollback()
            throw error
        }
    }
}
