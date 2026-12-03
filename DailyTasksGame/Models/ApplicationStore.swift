import Foundation
import OSLog
import SwiftData

@MainActor
struct ApplicationStore {
    private enum StoreError: LocalizedError {
        case validationFailed

        var errorDescription: String? { "移行前後のデータが一致しませんでした。" }
    }

    let legacyURL: URL
    let groupDirectory: URL

    // アプリと拡張は、このファイルが公開したストアだけを使用する。
    private var publicationURL: URL {
        PublishedStore.publicationURL(in: groupDirectory)
    }

    static func open() throws -> ModelContainer {
        let legacy = ModelConfiguration(schema: PublishedStore.schema, groupContainer: .none, cloudKitDatabase: .none)
        let group = try PublishedStore.groupDirectory()
        return try ApplicationStore(legacyURL: legacy.url, groupDirectory: group).open(didPublish: WidgetTimelineRefresh.request)
    }

    func open(
        didPublish: () -> Void = {}, verify: (StoreSnapshot, StoreSnapshot) -> Bool = { $0 == $1 }
    ) throws -> ModelContainer {
        if try exists(publicationURL) {
            return try Self.container(at: PublishedStore.publishedURL(in: groupDirectory))
        }

        let legacy = try exists(legacyURL) ? Self.container(at: legacyURL) : nil
        do {
            let container = try prepareAndPublish(legacy: legacy, verify: verify)
            didPublish()
            return container
        } catch {
            guard let legacy else { throw error }
            Logger(subsystem: "jp.ac.jec.cm0120.DailyTasksGame", category: "StoreMigration")
                .error("共有ストアへの移行に失敗したため、旧ストアを使用します。\(error.localizedDescription, privacy: .public)")
            return legacy
        }
    }

    static func container(at url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: PublishedStore.schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: PublishedStore.schema, configurations: configuration)
    }

    private func prepareAndPublish(
        legacy: ModelContainer?, verify: (StoreSnapshot, StoreSnapshot) -> Bool
    ) throws -> ModelContainer {
        let identifier = UUID()
        let url = PublishedStore.storeURL(in: groupDirectory, id: identifier)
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

    private func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            return false
        }
    }
}
