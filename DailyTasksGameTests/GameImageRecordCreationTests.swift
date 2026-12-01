import AppCore
import Foundation
import SwiftData
import Testing
import UIKit
@testable import DailyTasksGame

@MainActor
struct GameImageRecordCreationTests {
    private enum Failure: Error { case save }

    private func withSetup(_ body: (Game, ModelContext, RecordImageStore, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let game = try Game(name: "画像の記録", sortOrder: 0)
        context.insert(game)
        try context.save()
        try body(game, context, RecordImageStore(directory: root), root)
    }

    private func image() throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20), format: format).image {
            UIColor.systemPurple.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }.pngData())
    }

    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    @Test func periodKeyUsesGameDailyResetAtSavingTimeAcrossBoundary() throws {
        try withSetup { game, context, store, _ in
            let custom = try TaskItem(title: "個別23:59", game: game, sortOrder: 0)
            custom.setCustomReset(time: .init(hour: 23, minute: 59), weekday: nil)
            context.insert(custom)
            try context.save()
            let zone = try #require(TimeZone(secondsFromGMT: 0))
            for (time, expected) in [("2026-11-30T04:59:59Z", "2026-11-29"),
                                     ("2026-11-30T05:00:00Z", "2026-11-30")] {
                let now = try instant(time)
                let record = try GameImageRecordCreation.create(game: game, images: [image()], memo: "",
                                                                 context: context, store: store, now: now, timeZone: zone)
                #expect(record.periodKey == TaskCompletion.periods(for: game, now: now, timeZone: zone)?.daily.key)
                #expect(record.periodKey == expected)
                #expect(record.createdAt == now)
                #expect(record.game.id == game.id)
            }
        }
    }

    @Test func emptyAndWhitespaceMemoBecomeNilAndNonemptyMemoIsRetained() throws {
        try withSetup { game, context, store, _ in
            for memo in ["", " \n ", "  記録のメモ  "] {
                let record = try GameImageRecordCreation.create(game: game, images: [image()], memo: memo,
                                                                 context: context, store: store)
                #expect(record.memo == (memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : memo))
            }
        }
    }

    @Test func filesMatchSavedRecordAndFourImagesAreAccepted() throws {
        try withSetup { game, context, store, root in
            let data = try image()
            let record = try GameImageRecordCreation.create(game: game, images: [data, data, data, data], memo: "4枚",
                                                             context: context, store: store)
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
            #expect(record.imageFileNames.count == 4)
            #expect(Set(record.imageFileNames).count == 4)
            #expect(files.sorted() == record.imageFileNames.sorted())
            let allReadable = record.imageFileNames.allSatisfy { store.load($0) != nil }
            #expect(allReadable)
            let saved = try #require(context.fetch(FetchDescriptor<GameImageRecord>()).first)
            #expect(saved.id == record.id)
            #expect(saved.imageFileNames == record.imageFileNames)
        }
    }

    @Test func modelSaveFailureRemovesAttemptFilesAndKeepsExistingImage() throws {
        try withSetup { game, context, store, root in
            let data = try image()
            let old = try store.save(data)
            #expect(throws: (any Error).self) {
                try GameImageRecordCreation.create(game: game, images: [data, data], memo: "入力を保持",
                                                   context: context, store: store, save: { _ in throw Failure.save })
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
            #expect(files == [old])
            let records = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(records.isEmpty)
            #expect(store.load(old) != nil)
        }
    }

    @Test func partialImageWriteFailureCleansAlreadyWrittenFiles() throws {
        try withSetup { game, context, store, root in
            let data = try image()
            #expect(throws: (any Error).self) {
                try GameImageRecordCreation.create(game: game, images: [data, Data([1, 2, 3])], memo: "メモ",
                                                   context: context, store: store)
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
            let records = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(files.isEmpty)
            #expect(records.isEmpty)
        }
    }

    @Test func zeroAndFiveImagesAreRejectedBeforeWriting() throws {
        try withSetup { game, context, store, root in
            let data = try image()
            for images in [[Data](), Array(repeating: data, count: 5)] {
                #expect(throws: (any Error).self) {
                    try GameImageRecordCreation.create(game: game, images: images, memo: "",
                                                       context: context, store: store)
                }
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
            let records = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(files.isEmpty)
            #expect(records.isEmpty)
        }
    }

    @Test func multipleRecordsOnSameGameDayRemainSeparate() throws {
        try withSetup { game, context, store, _ in
            let now = try instant("2026-11-30T12:00:00Z")
            let data = try image()
            let first = try GameImageRecordCreation.create(game: game, images: [data], memo: "1件目",
                                                            context: context, store: store, now: now)
            let second = try GameImageRecordCreation.create(game: game, images: [data], memo: "2件目",
                                                             context: context, store: store, now: now)
            #expect(first.id != second.id)
            #expect(first.periodKey == second.periodKey)
            #expect(first.imageFileNames != second.imageFileNames)
            #expect(try context.fetchCount(FetchDescriptor<GameImageRecord>()) == 2)
        }
    }

    @Test func failedSaveCanBeRetriedWithSameInputs() throws {
        try withSetup { game, context, store, _ in
            let data = try image()
            let memo = "再試行するメモ"
            #expect(throws: (any Error).self) {
                try GameImageRecordCreation.create(game: game, images: [data], memo: memo,
                                                   context: context, store: store, save: { _ in throw Failure.save })
            }
            let record = try GameImageRecordCreation.create(game: game, images: [data], memo: memo,
                                                             context: context, store: store)
            #expect(record.memo == memo)
            #expect(store.load(record.imageFileNames.first) != nil)
            #expect(try context.fetchCount(FetchDescriptor<GameImageRecord>()) == 1)
        }
    }

    @Test func preparationForPreviewWritesNoFileOrRecord() throws {
        try withSetup { _, context, store, root in
            let prepared = try store.preparedData(image())
            #expect(UIImage(data: prepared) != nil)
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
            let records = try context.fetch(FetchDescriptor<GameImageRecord>())
            #expect(files.isEmpty)
            #expect(records.isEmpty)
        }
    }
}
