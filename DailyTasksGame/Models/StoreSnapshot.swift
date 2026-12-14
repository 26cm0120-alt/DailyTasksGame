import Foundation
import SwiftData

// 保存値と親のIDを値として比較する。逆参照はSwiftDataが親の指定から構築する。
struct StoreSnapshot: Equatable {
    private struct GameValues: Equatable {
        let id: UUID
        let name: String
        let resetTime: ResetTime
        let weeklyResetWeekday: Int
        let weeklyResetTime: ResetTime
        let isActive: Bool
        let notificationsEnabled: Bool
        let sortOrder: Int
        let note: String
        let colorPaletteIndex: Int
        let imageFileName: String?
    }

    private struct TaskValues: Equatable {
        let id: UUID
        let gameID: UUID
        let title: String
        let kind: TaskKind
        let isEnabled: Bool
        let sortOrder: Int
        let customResetWeekday: Int?
        let customResetTime: ResetTime?
    }

    private struct CompletionValues: Equatable {
        let id: UUID
        let taskID: UUID
        let periodKey: String
        let completedAt: Date
    }

    private struct ImageValues: Equatable {
        let id: UUID
        let gameID: UUID
        let periodKey: String
        let createdAt: Date
        let memo: String?
        let imageFileNames: [String]
    }

    private enum SnapshotError: Error {
        case duplicateID
        case missingParent
    }

    private let games: [UUID: GameValues]
    private let tasks: [UUID: TaskValues]
    private let completions: [UUID: CompletionValues]
    private let images: [UUID: ImageValues]

    init(context: ModelContext) throws {
        games = try Self.index(context.fetch(FetchDescriptor<Game>()).map { game in
            GameValues(id: game.id, name: game.name, resetTime: game.resetTime,
                       weeklyResetWeekday: game.weeklyResetWeekday, weeklyResetTime: game.weeklyResetTime,
                       isActive: game.isActive, notificationsEnabled: game.notificationsEnabled,
                       sortOrder: game.sortOrder, note: game.note,
                       colorPaletteIndex: game.colorPaletteIndex, imageFileName: game.imageFileName)
        }, by: \.id)
        tasks = try Self.index(context.fetch(FetchDescriptor<TaskItem>()).map { task in
            TaskValues(id: task.id, gameID: task.game.id, title: task.title, kind: task.kind,
                       isEnabled: task.isEnabled, sortOrder: task.sortOrder,
                       customResetWeekday: task.customResetWeekday, customResetTime: task.customResetTime)
        }, by: \.id)
        completions = try Self.index(context.fetch(FetchDescriptor<CompletionRecord>()).map { record in
            CompletionValues(id: record.id, taskID: record.task.id, periodKey: record.periodKey,
                             completedAt: record.completedAt)
        }, by: \.id)
        images = try Self.index(context.fetch(FetchDescriptor<GameImageRecord>()).map { record in
            ImageValues(id: record.id, gameID: record.game.id, periodKey: record.periodKey,
                        createdAt: record.createdAt, memo: record.memo, imageFileNames: record.imageFileNames)
        }, by: \.id)
    }

    private static func index<Value>(_ values: [Value], by id: KeyPath<Value, UUID>) throws -> [UUID: Value] {
        try Dictionary(values.map { ($0[keyPath: id], $0) }, uniquingKeysWith: { _, _ in
            throw SnapshotError.duplicateID
        })
    }

    func insert(into context: ModelContext) throws {
        var insertedGames: [UUID: Game] = [:]
        for values in games.values {
            let game = try Game(name: values.name, sortOrder: values.sortOrder, resetTime: values.resetTime,
                                weeklyResetWeekday: values.weeklyResetWeekday, weeklyResetTime: values.weeklyResetTime,
                                isActive: values.isActive, notificationsEnabled: values.notificationsEnabled,
                                note: values.note)
            game.id = values.id
            game.colorPaletteIndex = values.colorPaletteIndex
            game.imageFileName = values.imageFileName
            context.insert(game)
            insertedGames[game.id] = game
        }

        var insertedTasks: [UUID: TaskItem] = [:]
        for values in tasks.values {
            guard let game = insertedGames[values.gameID] else { throw SnapshotError.missingParent }
            let task = try TaskItem(title: values.title, game: game, sortOrder: values.sortOrder,
                                    kind: values.kind, isEnabled: values.isEnabled)
            task.id = values.id
            task.customResetWeekday = values.customResetWeekday
            task.customResetTime = values.customResetTime
            context.insert(task)
            insertedTasks[task.id] = task
        }

        for values in completions.values {
            guard let task = insertedTasks[values.taskID] else { throw SnapshotError.missingParent }
            let record = CompletionRecord(task: task, periodKey: values.periodKey, completedAt: values.completedAt)
            record.id = values.id
            context.insert(record)
        }

        for values in images.values {
            guard let game = insertedGames[values.gameID] else { throw SnapshotError.missingParent }
            let record = try GameImageRecord(game: game, periodKey: values.periodKey, createdAt: values.createdAt,
                                             memo: values.memo, imageFileNames: values.imageFileNames)
            record.id = values.id
            context.insert(record)
        }
    }
}
