import Foundation
import SwiftData

@Model
final class GameImageRecord {
    var id: UUID
    var game: Game
    var periodKey: String
    var createdAt: Date
    var memo: String?
    private(set) var imageFileNames: [String]

    enum ValidationError: LocalizedError, Equatable {
        case tooManyImages
        var errorDescription: String? { "画像は4枚までです。" }
    }

    init(game: Game, periodKey: String, createdAt: Date = .now, memo: String? = nil,
         imageFileNames: [String]) throws {
        guard imageFileNames.count <= 4 else { throw ValidationError.tooManyImages }
        id = UUID()
        self.game = game
        self.periodKey = periodKey
        self.createdAt = createdAt
        self.memo = memo
        self.imageFileNames = imageFileNames
    }
}
