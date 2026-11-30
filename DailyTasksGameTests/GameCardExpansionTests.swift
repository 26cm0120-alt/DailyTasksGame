import Foundation
import Testing
@testable import DailyTasksGame

@MainActor
struct GameCardExpansionTests {
    private func withStore(_ body: @MainActor (GameCardExpansionStore) throws -> Void) throws {
        let suite = "GameCardExpansionTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(GameCardExpansionStore(defaults: defaults))
    }

    @Test func staysCollapsedBeforeBoundaryAndOpensAtBoundary() throws {
        try withStore { store in
            let id = UUID()
            let boundary = Date(timeIntervalSince1970: 1_800_000_000)
            store.collapse(gameID: id, nextBoundary: boundary)
            #expect(!store.isExpanded(gameID: id, now: boundary.addingTimeInterval(-1)))
            #expect(store.isExpanded(gameID: id, now: boundary))
            #expect(store.isExpanded(gameID: id, now: boundary.addingTimeInterval(-1)))
        }
    }

    @Test func expiredBoundaryOpensAndRemovesSavedCollapse() throws {
        try withStore { store in
            let id = UUID()
            let boundary = Date(timeIntervalSince1970: 1_800_000_000)
            store.collapse(gameID: id, nextBoundary: boundary)
            #expect(store.isExpanded(gameID: id, now: boundary.addingTimeInterval(1)))
            #expect(store.isExpanded(gameID: id, now: boundary.addingTimeInterval(-100)))
        }
    }

    @Test func noBoundaryKeepsCollapseUntilManualOpen() throws {
        try withStore { store in
            let id = UUID()
            store.collapse(gameID: id, nextBoundary: nil)
            #expect(!store.isExpanded(gameID: id, now: .distantFuture))
            store.open(gameID: id)
            #expect(store.isExpanded(gameID: id, now: .distantFuture))
        }
    }

    @Test func savedCollapseSurvivesNewStoreInstance() throws {
        try withStore { store in
            let id = UUID()
            store.collapse(gameID: id, nextBoundary: nil)
            let reopened = GameCardExpansionStore(defaults: store.defaults)
            #expect(!reopened.isExpanded(gameID: id, now: .now))
            reopened.open(gameID: id)
            #expect(store.isExpanded(gameID: id, now: .now))
        }
    }

    @Test func completedCardsIgnoreButDoNotEraseManualState() throws {
        try withStore { store in
            let id = UUID()
            store.collapse(gameID: id, nextBoundary: nil)
            #expect(store.isExpanded(gameID: id, isComplete: true, completedExpanded: true, now: .now))
            #expect(!store.isExpanded(gameID: id, isComplete: true, completedExpanded: false, now: .now))
            #expect(!store.isExpanded(gameID: id, isComplete: false, completedExpanded: true, now: .now))
        }
    }

    @Test func deletionCleanupDoesNotAffectAnotherGame() throws {
        try withStore { store in
            let id = UUID()
            let other = UUID()
            store.collapse(gameID: id, nextBoundary: nil)
            store.collapse(gameID: other, nextBoundary: nil)
            store.open(gameID: id)
            #expect(store.isExpanded(gameID: id, now: .now))
            #expect(!store.isExpanded(gameID: other, now: .now))
        }
    }
}
