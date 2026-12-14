import Foundation
import SwiftData
import Testing
import UIKit
@testable import DailyTasksGame

@MainActor
struct GameImageStoreTests {
    private enum SaveFailure: Error { case expected }

    private func image(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            context.cgContext.setFillColor(UIColor.systemBlue.cgColor)
            context.cgContext.fill(bounds)
        }
        return try #require(image.pngData())
    }

    private func withStore(_ body: @MainActor (GameImageStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(GameImageStore(directory: root))
    }

    @Test func landscapeIsResizedWithoutChangingAspectRatio() throws {
        try withStore { store in
            let name = try store.save(image(width: 2048, height: 1024))
            let loaded = try #require(store.load(name))
            let pixels = try #require(loaded.cgImage)
            #expect(pixels.width == 1024)
            #expect(pixels.height == 512)
        }
    }

    @Test func portraitIsResizedWithoutCropping() throws {
        try withStore { store in
            let name = try store.save(image(width: 1000, height: 2000))
            let loaded = try #require(store.load(name))
            let pixels = try #require(loaded.cgImage)
            #expect(pixels.width == 512)
            #expect(pixels.height == 1024)
        }
    }

    @Test func smallImageKeepsItsPixelDimensions() throws {
        try withStore { store in
            let name = try store.save(image(width: 320, height: 160))
            let loaded = try #require(store.load(name))
            let pixels = try #require(loaded.cgImage)
            #expect(pixels.width == 320)
            #expect(pixels.height == 160)
        }
    }

    @Test func deletionRemovesFileAndUnreadableImagesReturnNil() throws {
        try withStore { store in
            let name = try store.save(image(width: 40, height: 40))
            #expect(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent(name).path))
            try store.delete(name)
            #expect(!FileManager.default.fileExists(atPath: store.directory.appendingPathComponent(name).path))
            #expect(store.load(name) == nil)
            let corrupt = store.directory.appendingPathComponent("corrupt.png")
            try Data([0, 1, 2]).write(to: corrupt)
            #expect(store.load("corrupt.png") == nil)
            try store.delete(name)
            try store.delete(nil)
        }
    }

    @Test func invalidInputDoesNotWriteAnImage() throws {
        try withStore { store in
            do {
                _ = try store.save(Data([0, 1, 2]))
                Issue.record("不正な画像を保存してはいけない")
            } catch {
                #expect(error is GameImageStore.ImageError)
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
            #expect(files.isEmpty)
        }
    }

    @Test func replacementIsFinalizedOnlyAfterModelSave() throws {
        try withStore { store in
            let old = try store.save(image(width: 30, height: 30))
            var savedName: String?
            try store.commit(.replace(image(width: 80, height: 40)), previousName: old) { name in
                #expect(store.load(name) == nil)
                #expect(store.load(old) != nil)
                savedName = name
            } restoreModel: {
                Issue.record("成功時に差し戻してはいけない")
            }
            #expect(savedName != nil)
            #expect(store.load(savedName) != nil)
            #expect(store.load(old) == nil)
        }
    }

    @Test func modelSaveFailurePreservesOldFileAndLeavesNoNewFile() throws {
        try withStore { store in
            let old = try store.save(image(width: 30, height: 30))
            let original = try Data(contentsOf: store.directory.appendingPathComponent(old))
            do {
                try store.commit(.replace(image(width: 80, height: 40)), previousName: old) { _ in
                    throw SaveFailure.expected
                } restoreModel: {
                    Issue.record("モデル保存前の失敗では差し戻し保存は不要")
                }
                Issue.record("保存失敗を通知する必要がある")
            } catch {
                #expect(error is SaveFailure)
            }
            #expect(try Data(contentsOf: store.directory.appendingPathComponent(old)) == original)
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == [old])
        }
    }

    @Test func removingImageWaitsForModelSaveAndPreservesFileOnFailure() throws {
        try withStore { store in
            let old = try store.save(image(width: 30, height: 30))
            do {
                try store.commit(.remove, previousName: old) { _ in throw SaveFailure.expected }
                    restoreModel: { Issue.record("保存失敗時の二重保存は禁止") }
                Issue.record("保存失敗を通知する必要がある")
            } catch { #expect(error is SaveFailure) }
            #expect(store.load(old) != nil)
            try store.commit(.remove, previousName: old) { name in
                #expect(name == nil)
                #expect(store.load(old) != nil)
            } restoreModel: { Issue.record("成功時は差し戻さない") }
            #expect(store.load(old) == nil)
        }
    }

    @Test func fileFinalizationFailureRestoresSavedGameValues() throws {
        try withStore { store in
            let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let game = try Game(name: "元の名前", sortOrder: 0)
            context.insert(game)
            let old = try store.save(image(width: 30, height: 30))
            game.imageFileName = old
            try context.save()
            let previous = GameEditSnapshot(game)
            var restored = false
            do {
                try store.commit(.replace(image(width: 80, height: 40)), previousName: old) { name in
                    game.name = "変更した名前"
                    game.imageFileName = name
                    try context.save()
                    // 正式ファイルの確定時に衝突する状況を再現する。
                    let fileName = try #require(name)
                    try Data([0]).write(to: store.directory.appendingPathComponent(fileName))
                } restoreModel: {
                    previous.restore(game)
                    try context.save()
                    restored = true
                }
                Issue.record("ファイルの確定失敗を通知する必要がある")
            } catch { #expect(restored) }
            #expect(game.name == "元の名前")
            #expect(game.imageFileName == old)
            #expect(store.load(old) != nil)
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == [old])
        }
    }

    @Test func unchangedImageDoesNotRewriteOrRemoveItsFile() throws {
        try withStore { store in
            let old = try store.save(image(width: 30, height: 30))
            let original = try Data(contentsOf: store.directory.appendingPathComponent(old))
            try store.commit(.unchanged, previousName: old) { name in
                #expect(name == old)
            } restoreModel: { Issue.record("変更なしでは差し戻さない") }
            #expect(try Data(contentsOf: store.directory.appendingPathComponent(old)) == original)
        }
    }

    @Test func imageFileNameSurvivesReopeningStore() throws {
        try withStore { store in
            let url = store.directory.appendingPathComponent("roundtrip.store")
            let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self])
            @MainActor func seed() throws -> String {
                let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: schema, configurations: [config])
                let context = ModelContext(container)
                let game = try Game(name: "画像のあるゲーム", sortOrder: 0)
                #expect(game.imageFileName == nil)
                let name = try store.save(image(width: 40, height: 40))
                game.imageFileName = name
                context.insert(game)
                try context.save()
                return name
            }
            let name = try seed()
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let game = try #require(context.fetch(FetchDescriptor<Game>()).first)
            #expect(game.imageFileName == name)
            #expect(store.load(game.imageFileName) != nil)
        }
    }

    @Test func legacyGamesMigrateWithNoImage() throws {
        let fixture = try #require(Bundle(for: GameImageFixtureAnchor.self).url(forResource: "TaskResetLegacy", withExtension: "sqlite"))
        try withStore { store in
            let url = store.directory.appendingPathComponent("migration.store")
            try FileManager.default.copyItem(at: fixture, to: url)
            let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self])
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let games = try context.fetch(FetchDescriptor<Game>())
            #expect(games.count == 1)
            #expect(games.first?.imageFileName == nil)
            #expect(games.first?.notificationsEnabled == true)
            #expect(try context.fetch(FetchDescriptor<TaskItem>()).count == 2)
            #expect(try context.fetch(FetchDescriptor<CompletionRecord>()).count == 2)
        }
    }
}

private final class GameImageFixtureAnchor: NSObject {}
