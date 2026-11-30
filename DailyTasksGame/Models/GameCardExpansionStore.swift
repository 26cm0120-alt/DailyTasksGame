import Foundation

struct GameCardExpansionStore {
    private nonisolated struct Collapsed: Codable {
        let boundary: Date?
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ gameID: UUID) -> String { "game-card-collapsed.\(gameID.uuidString)" }

    func isExpanded(gameID: UUID, now: Date) -> Bool {
        guard let data = defaults.data(forKey: key(gameID)) else { return true }
        guard let state = try? JSONDecoder().decode(Collapsed.self, from: data) else {
            open(gameID: gameID)
            return true
        }
        if let boundary = state.boundary, now >= boundary {
            open(gameID: gameID)
            return true
        }
        return false
    }

    func collapse(gameID: UUID, nextBoundary: Date?) {
        let data = try? JSONEncoder().encode(Collapsed(boundary: nextBoundary))
        defaults.set(data, forKey: key(gameID))
    }

    func open(gameID: UUID) {
        defaults.removeObject(forKey: key(gameID))
    }

    // 完了中は従来の自動折りたたみだけを使い、手動状態を参照・変更しない。
    func isExpanded(gameID: UUID, isComplete: Bool, completedExpanded: Bool, now: Date) -> Bool {
        isComplete ? completedExpanded : isExpanded(gameID: gameID, now: now)
    }
}
