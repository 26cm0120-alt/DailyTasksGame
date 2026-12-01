import AppCore
import Foundation
import SwiftData
import Testing
import UIKit
@testable import DailyTasksGame

@MainActor
struct GameGalleryTests {
    private func withStore(_ body: (RecordImageStore, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(RecordImageStore(directory: root), root)
    }

    private func image(_ width: Int, _ height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return try #require(renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }.pngData())
    }

    private func context() throws -> ModelContext {
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @Test func landscapeRecordResizesTo2048AndPreservesRatio() throws {
        try withStore { store, _ in
            let name = try store.save(image(4096, 2048))
            let loaded = try #require(store.load(name)?.cgImage)
            #expect(loaded.width == 2048)
            #expect(loaded.height == 1024)
        }
    }

    @Test func portraitRecordResizesWithoutCropping() throws {
        try withStore { store, _ in
            let name = try store.save(image(1600, 3200))
            let loaded = try #require(store.load(name)?.cgImage)
            #expect(loaded.width == 1024)
            #expect(loaded.height == 2048)
        }
    }

    @Test func smallRecordKeepsDimensionsAndCanBeDeleted() throws {
        try withStore { store, root in
            let name = try store.save(image(100, 50))
            let loaded = try #require(store.load(name)?.cgImage)
            #expect(loaded.width == 100)
            #expect(loaded.height == 50)
            try store.delete([name, name])
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path))
            #expect(store.load(name) == nil)
            try store.delete([name])
        }
    }

    @Test func invalidRecordDataAndPathsAreRejected() throws {
        try withStore { store, _ in
            #expect(throws: (any Error).self) { try store.save(Data([1, 2, 3])) }
            #expect(throws: (any Error).self) { try store.delete(["../outside.png"]) }
            #expect(store.load("missing.png") == nil)
        }
    }

    @Test func sortUsesPeriodThenCreationTimeAndAllowsSameDay() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let a = try GameImageRecord(game: game, periodKey: "2026-11-28", createdAt: Date(timeIntervalSince1970: 300), imageFileNames: [])
        let b = try GameImageRecord(game: game, periodKey: "2026-11-29", createdAt: Date(timeIntervalSince1970: 100), imageFileNames: [])
        let c = try GameImageRecord(game: game, periodKey: "2026-11-29", createdAt: Date(timeIntervalSince1970: 200), imageFileNames: [])
        #expect(GameGalleryData.sorted([b, a, c]).map(\.id) == [c.id, b.id, a.id])
    }

    @Test func modelAllowsFourImagesAndRejectsFive() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let record = try GameImageRecord(game: game, periodKey: "2026-11-29", memo: "メモ", imageFileNames: ["a", "b", "c", "d"])
        #expect(record.imageFileNames.count == 4)
        #expect(record.memo == "メモ")
        #expect(throws: GameImageRecord.ValidationError.tooManyImages) {
            try GameImageRecord(game: game, periodKey: "2026-11-29", imageFileNames: ["a", "b", "c", "d", "e"])
        }
    }

    @Test func galleryAchievementMatchesDetailWithIndividualReset() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 0))
        let now = try #require(ISO8601DateFormatter().date(from: "2026-11-30T18:00:00Z"))
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let normal = try TaskItem(title: "通常", game: game, sortOrder: 0)
        let custom = try TaskItem(title: "個別", game: game, sortOrder: 1)
        custom.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
        let disabled = try TaskItem(title: "無効", game: game, sortOrder: 2, isEnabled: false)
        let completions = [CompletionRecord(task: normal, periodKey: "2026-11-29", completedAt: now),
                           CompletionRecord(task: custom, periodKey: "2026-11-28", completedAt: now),
                           CompletionRecord(task: normal, periodKey: "2026-11-30", completedAt: now)]
        let keys = ["2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01"]
        let records = try keys.map { try GameImageRecord(game: game, periodKey: $0, imageFileNames: []) }
        let states = GameGalleryData.states(game: game, imageRecords: records, tasks: [normal, custom, disabled],
                                           completions: completions, now: now, timeZone: zone)
        for record in records {
            let month = try #require(ISO8601DateFormatter().date(from: "\(record.periodKey)T12:00:00Z"))
            let detail = try #require(GameDetailData.snapshot(game: game, tasks: [normal, custom, disabled], records: completions,
                                                             now: now, month: month, timeZone: zone))
            #expect(states[record.periodKey] == detail.days.first { $0.key == record.periodKey }?.state)
        }
        #expect(states["2026-11-28"] == .unachieved)
        #expect(states["2026-11-29"] == .achieved)
        #expect(states["2026-11-30"] == .partial)
        #expect(states["2026-12-01"] == .future)
    }

    @Test func malformedPeriodIsUnavailableRatherThanGuessed() throws {
        let game = try Game(name: "ゲーム", sortOrder: 0)
        let record = try GameImageRecord(game: game, periodKey: "2026-02-30", imageFileNames: [])
        let states = GameGalleryData.states(game: game, imageRecords: [record], tasks: [], completions: [], now: .now)
        #expect(states[record.periodKey] == .unavailable)
    }

    @Test func gameCascadeAndFileCollectionKeepOtherGameIntact() throws {
        try withStore { store, root in
            let context = try context()
            let game = try Game(name: "ゲーム", sortOrder: 0)
            let other = try Game(name: "別ゲーム", sortOrder: 1)
            context.insert(game)
            context.insert(other)
            let a = try store.save(image(40, 20))
            let b = try store.save(image(20, 40))
            let retained = try store.save(image(20, 20))
            context.insert(try GameImageRecord(game: game, periodKey: "2026-11-29", imageFileNames: [a, b]))
            context.insert(try GameImageRecord(game: game, periodKey: "2026-11-30", imageFileNames: [b]))
            context.insert(try GameImageRecord(game: other, periodKey: "2026-11-30", imageFileNames: [retained]))
            try context.save()
            let names = RecordImageStore.fileNames(for: game)
            #expect(names == [a, b].sorted())
            context.delete(game)
            try context.save()
            try store.delete(names)
            let remaining = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(remaining.count == 1)
            #expect(remaining.first?.game.id == other.id)
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(a).path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(b).path))
            #expect(store.load(retained) != nil)
        }
    }

    @Test func deletingRecordRemovesSavedModelAndItsFiles() throws {
        try withStore { store, _ in
            let context = try context()
            let game = try Game(name: "ゲーム", sortOrder: 0)
            context.insert(game)
            let name = try store.save(image(30, 20))
            let record = try GameImageRecord(game: game, periodKey: "2026-11-30", imageFileNames: [name])
            context.insert(record)
            try context.save()
            let error = try RecordImageStore.deleteRecord(record, context: context, store: store)
            #expect(error == nil)
            let records = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(records.isEmpty)
            #expect(store.load(name) == nil)
            #expect(game.imageRecords.isEmpty)
        }
    }
    @Test func failedModelSaveKeepsRecordImageFiles() throws {
        enum Failure: Error { case save }
        try withStore { store, _ in
            let name = try store.save(image(30, 20))
            #expect(throws: (any Error).self) {
                try store.deleteAfterSaving([name]) { throw Failure.save }
            }
            #expect(store.load(name) != nil)
        }
    }

    @Test func deletionStartsOnlyAfterSaveSucceeded() throws {
        try withStore { store, _ in
            let name = try store.save(image(30, 20))
            var saved = false
            let error = try store.deleteAfterSaving([name]) {
                #expect(store.load(name) != nil)
                saved = true
            }
            #expect(saved)
            #expect(error == nil)
            #expect(store.load(name) == nil)
        }
    }

    @Test func recordMetadataAndInverseSurviveReopeningStore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("roundtrip.store")
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])
        let created = Date(timeIntervalSince1970: 1_795_000_000)
        @MainActor func seed() throws -> UUID {
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
            let game = try Game(name: "ゲーム", sortOrder: 0)
            context.insert(game)
            let record = try GameImageRecord(game: game, periodKey: "2026-11-30", createdAt: created,
                                             memo: "記録メモ", imageFileNames: ["a.png", "b.png"])
            context.insert(record)
            try context.save()
            return record.id
        }
        let id = try seed()
        let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let record = try #require(context.fetch(FetchDescriptor<GameImageRecord>()).first)
        #expect(record.id == id)
        #expect(record.periodKey == "2026-11-30")
        #expect(record.createdAt == created)
        #expect(record.memo == "記録メモ")
        #expect(record.imageFileNames == ["a.png", "b.png"])
        #expect(record.game.imageRecords.map(\.id) == [id])
    }

}
