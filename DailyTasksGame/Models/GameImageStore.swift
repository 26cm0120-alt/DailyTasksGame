import Foundation
import ImageIO
import UIKit

enum GameImageDraft: Equatable {
    case unchanged
    case replace(Data)
    case remove
}

struct GameImageStore {
    enum ImageError: LocalizedError {
        case invalidImage
        case invalidFileName
        case recoveryFailed

        var errorDescription: String? {
            switch self {
            case .invalidImage: "画像を読み込めませんでした。別の画像を選んでください。"
            case .invalidFileName: "画像ファイル名を確認できませんでした。"
            case .recoveryFailed: "画像の保存状態を元に戻せませんでした。もう一度お試しください。"
            }
        }
    }

    let directory: URL
    private let maximumPixelSize: Int

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GameImages", isDirectory: true), maximumPixelSize: Int = 1024) {
        precondition(maximumPixelSize > 0)
        self.maximumPixelSize = maximumPixelSize
        self.directory = directory
    }

    // 元の画素数以下にだけ縮小する。向きを正規化し、比率を保って全体を残す。
    func resizedData(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
              width.intValue > 0, height.intValue > 0 else { throw ImageError.invalidImage }
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: min(maximumPixelSize, max(width.intValue, height.intValue))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let png = UIImage(cgImage: image).pngData() else { throw ImageError.invalidImage }
        return png
    }

    func save(_ data: Data) throws -> String {
        let png = try resizedData(data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).png"
        try png.write(to: fileURL(name), options: .atomic)
        return name
    }

    func load(_ name: String?) -> UIImage? {
        guard let name, let url = try? fileURL(name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    func delete(_ name: String?) throws {
        guard let name else { return }
        let url = try fileURL(name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(_ name: String) throws -> URL {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\")
        else { throw ImageError.invalidFileName }
        return directory.appendingPathComponent(name)
    }

    // 一時領域への準備→モデル保存→正式ファイルの確定→旧画像削除の順。
    // 確定時のI/Oが失敗した場合は、呼び出し側のモデル保存も差し戻す。
    func commit(
        _ draft: GameImageDraft, previousName: String?,
        saveModel: (String?) throws -> Void, restoreModel: () throws -> Void
    ) throws {
        if draft == .unchanged {
            try saveModel(previousName)
            return
        }
        var temporary: URL?
        var newName: String?
        if case let .replace(data) = draft {
            let png = try resizedData(data)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let stage = FileManager.default.temporaryDirectory.appendingPathComponent("game-image-\(UUID().uuidString).png")
            try png.write(to: stage, options: .atomic)
            temporary = stage
            newName = "\(UUID().uuidString).png"
        }
        defer {
            if let temporary { try? FileManager.default.removeItem(at: temporary) }
        }
        try saveModel(newName)
        do {
            if let temporary, let newName {
                try FileManager.default.moveItem(at: temporary, to: fileURL(newName))
            }
            try delete(previousName)
        } catch {
            let fileError = error
            do { try restoreModel() } catch {
                // 差し戻しも失敗した場合は、データを失わないよう両画像を残す。
                throw ImageError.recoveryFailed
            }
            try? delete(newName)
            throw fileError
        }
    }
}

// 画像ファイルの確定に失敗した場合、編集で保存した値を元へ戻すために使う。
struct GameEditSnapshot {
    let name: String
    let reset: ResetTime
    let weekday: Int
    let weeklyReset: ResetTime
    let note: String
    let color: Int
    let active: Bool
    let notificationsEnabled: Bool
    let image: String?

    init(_ game: Game) {
        name = game.name
        reset = game.resetTime
        weekday = game.weeklyResetWeekday
        weeklyReset = game.weeklyResetTime
        note = game.note
        color = game.colorPaletteIndex
        active = game.isActive
        notificationsEnabled = game.notificationsEnabled
        image = game.imageFileName
    }

    func restore(_ game: Game) {
        game.name = name
        game.resetTime = reset
        game.weeklyResetWeekday = weekday
        game.weeklyResetTime = weeklyReset
        game.note = note
        game.colorPaletteIndex = color
        game.isActive = active
        game.notificationsEnabled = notificationsEnabled
        game.imageFileName = image
    }
}
