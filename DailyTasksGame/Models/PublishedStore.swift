import Foundation
import SwiftData

@MainActor
enum PublishedStore {
    static let groupIdentifier = "group.jp.ac.jec.cm0120.DailyTasksGame"
    static let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])

    enum StoreError: LocalizedError {
        case groupUnavailable
        case invalidPublication
        case publishedStoreMissing

        var errorDescription: String? {
            switch self {
            case .groupUnavailable: "共有データの保存先を開けませんでした。"
            case .invalidPublication: "共有データの保存先を確認できませんでした。"
            case .publishedStoreMissing: "共有データのファイルが見つかりませんでした。"
            }
        }
    }

    static func groupDirectory() throws -> URL {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
        else { throw StoreError.groupUnavailable }
        return url
    }

    static func publicationURL(in directory: URL) -> URL {
        directory.appendingPathComponent("CurrentStore")
    }

    static func storeURL(in directory: URL, id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("DailyTasks.store")
    }

    static func publishedURL(in directory: URL) throws -> URL {
        let data = try Data(contentsOf: publicationURL(in: directory))
        guard let value = String(data: data, encoding: .utf8), let id = UUID(uuidString: value)
        else { throw StoreError.invalidPublication }

        let url = storeURL(in: directory, id: id)
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            throw StoreError.publishedStoreMissing
        }
        return url
    }

    static func readOnlyContainer(in directory: URL) throws -> ModelContainer {
        let url = try publishedURL(in: directory)
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw StoreError.publishedStoreMissing }
        let configuration = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
