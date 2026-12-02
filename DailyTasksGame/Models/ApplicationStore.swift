import Foundation
import OSLog
import SwiftData

@MainActor
struct ApplicationStore {
    static let groupIdentifier = "group.jp.ac.jec.cm0120.DailyTasksGame"
    static let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])

    private enum StoreError: LocalizedError {
        case groupUnavailable
        case invalidPublication
        case publishedStoreMissing
        case validationFailed

        var errorDescription: String? {
            switch self {
            case .groupUnavailable: "共有データの保存先を開けませんでした。"
            case .invalidPublication: "共有データの保存先を確認できませんでした。"
            case .publishedStoreMissing: "共有データのファイルが見つかりませんでした。"
            case .validationFailed: "移行前後のデータが一致しませんでした。"
            }
        }
    }

    let legacyURL: URL
    let groupDirectory: URL

    // アプリと拡張は、このファイルが公開したストアだけを使用する。
    private var publicationURL: URL {
        groupDirectory.appendingPathComponent("CurrentStore")
    }

    static func open() throws -> ModelContainer {
        let legacy = ModelConfiguration(schema: schema, groupContainer: .none, cloudKitDatabase: .none)
        guard let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: groupIdentifier
        ) else { throw StoreError.groupUnavailable }
        return try ApplicationStore(legacyURL: legacy.url, groupDirectory: group).open()
    }

    func open(verify: (StoreSnapshot, StoreSnapshot) -> Bool = { $0 == $1 }) throws -> ModelContainer {
        if try exists(publicationURL) {
            let published = try Data(contentsOf: publicationURL)
            guard let directory = String(data: published, encoding: .utf8),
                  let identifier = UUID(uuidString: directory)
            else { throw StoreError.invalidPublication }
            let url = storeURL(for: identifier)
            guard try exists(url) else { throw StoreError.publishedStoreMissing }
            return try Self.container(at: url)
        }

        let legacy = try exists(legacyURL) ? Self.container(at: legacyURL) : nil
        do {
            return try prepareAndPublish(legacy: legacy, verify: verify)
        } catch {
            guard let legacy else { throw error }
            Logger(subsystem: "jp.ac.jec.cm0120.DailyTasksGame", category: "StoreMigration")
                .error("共有ストアへの移行に失敗したため、旧ストアを使用します。\(error.localizedDescription, privacy: .public)")
            return legacy
        }
    }

    static func container(at url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    private func prepareAndPublish(
        legacy: ModelContainer?, verify: (StoreSnapshot, StoreSnapshot) -> Bool
    ) throws -> ModelContainer {
        let identifier = UUID()
        let url = storeURL(for: identifier)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            if let legacy {
                let source = try StoreSnapshot(context: legacy.mainContext)
                try write(source, to: url)
                let reopened = try Self.container(at: url)
                let copied = try StoreSnapshot(context: reopened.mainContext)
                guard verify(source, copied) else { throw StoreError.validationFailed }
                try publish(identifier)
                return reopened
            }

            let fresh = try Self.container(at: url)
            try publish(identifier)
            return fresh
        } catch {
            // この起動で作った未公開の作業用ストアだけを片付ける。
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private func write(_ snapshot: StoreSnapshot, to url: URL) throws {
        let candidate = try Self.container(at: url)
        try snapshot.insert(into: candidate.mainContext)
        try candidate.mainContext.save()
    }

    private func publish(_ identifier: UUID) throws {
        // DBと付随ファイルの場所は動かさず、検証済みストアの参照だけを原子的に公開する。
        try Data(identifier.uuidString.utf8).write(to: publicationURL, options: .atomic)
    }

    private func storeURL(for identifier: UUID) -> URL {
        groupDirectory.appendingPathComponent(identifier.uuidString, isDirectory: true)
            .appendingPathComponent("DailyTasks.store")
    }

    private func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            return false
        }
    }
}
