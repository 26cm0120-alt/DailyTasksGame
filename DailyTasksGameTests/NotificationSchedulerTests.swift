import AppCore
import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import DailyTasksGame

@MainActor
struct NotificationSchedulerTests {
    private final class FakeCenter: NotificationCenterClient {
        let status: UNAuthorizationStatus
        var authorizationReads = 0
        var cancellations = 0
        var cancellationCountsAtAdd: [Int] = []
        var requests: [UNNotificationRequest] = []
        var rejectFirstRequest = false

        init(status: UNAuthorizationStatus) {
            self.status = status
        }

        func authorizationStatus() async -> UNAuthorizationStatus {
            authorizationReads += 1
            return status
        }

        func removeAllPendingRequests() {
            cancellations += 1
            requests.removeAll()
        }

        func add(_ request: UNNotificationRequest) async throws {
            cancellationCountsAtAdd.append(cancellations)
            if rejectFirstRequest && cancellationCountsAtAdd.count == 1 {
                throw CocoaError(.fileWriteUnknown)
            }
            requests.append(request)
        }
    }

    private func withDefaults(_ body: (UserDefaults, String) async throws -> Void) async throws {
        let suite = "NotificationSchedulerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults, suite)
    }

    @Test func settingsDefaultToOffAndSixtyMinutesAndPersistChanges() async throws {
        try await withDefaults { defaults, suite in
            let settings = NotificationSettingsStore(defaults: defaults)
            #expect(!settings.isEnabled)
            #expect(settings.leadTimeMinutes == 60)
            settings.isEnabled = true
            settings.leadTimeMinutes = 0

            let reopenedDefaults = try #require(UserDefaults(suiteName: suite))
            let reopened = NotificationSettingsStore(defaults: reopenedDefaults)
            #expect(reopened.isEnabled)
            #expect(reopened.leadTimeMinutes == 0)
        }
    }

    @Test func disabledCancelsWithoutCheckingAuthorizationOrFetchingGames() async throws {
        try await withDefaults { defaults, _ in
            let center = FakeCenter(status: .authorized)
            await NotificationScheduler(center: center).refresh(
                settings: NotificationSettingsStore(defaults: defaults), games: {
                    Issue.record("オフのときはゲームを取得しない")
                    return []
                }
            )
            #expect(center.cancellations == 1)
            #expect(center.authorizationReads == 0)
            #expect(center.cancellationCountsAtAdd.isEmpty)
        }
    }

    @Test(arguments: [UNAuthorizationStatus.notDetermined, .denied, .provisional, .ephemeral])
    func unauthorizedCancelsWithoutRegistering(status: UNAuthorizationStatus) async throws {
        try await withDefaults { defaults, _ in
            let settings = NotificationSettingsStore(defaults: defaults)
            settings.isEnabled = true
            let center = FakeCenter(status: status)
            await NotificationScheduler(center: center).refresh(settings: settings, games: {
                Issue.record("許可されていないときはゲームを取得しない")
                return []
            })
            #expect(center.authorizationReads == 1)
            #expect(center.cancellations == 1)
            #expect(center.cancellationCountsAtAdd.isEmpty)
        }
    }

    @Test(arguments: [0, 15])
    func authorizedScheduleUsesCalculatorDatesAndGameDayIdentifiers(lead: Int) async throws {
        try await withDefaults { defaults, _ in
            let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
            let formatter = ISO8601DateFormatter()
            let now = try #require(formatter.date(from: "2099-12-05T05:00:00+09:00"))
            let settings = NotificationSettingsStore(defaults: defaults)
            settings.isEnabled = true
            settings.leadTimeMinutes = lead
            let reset = GameDayCalculator.ResetTime(hour: 5, minute: 0)
            let game = NotificationScheduleCalculator.Game(
                id: UUID(), name: "テストゲーム", isActive: true, dailyReset: reset,
                tasks: [.init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: [])]
            )
            let center = FakeCenter(status: .authorized)
            let scheduler = NotificationScheduler(center: center)
            let calendar = Calendar(identifier: .gregorian)
            let expected = NotificationScheduleCalculator.schedules(
                games: [game], leadTimeMinutes: lead, now: now, calendar: calendar, timeZone: zone
            )
            for _ in 0..<2 {
                await scheduler.refresh(settings: settings, games: { [game] }, now: { now },
                                        calendar: calendar, timeZone: zone)
                #expect(center.requests.count == 3)
                let identifiers = center.requests.map(\.identifier)
                #expect(identifiers == ["05", "06", "07"].map { "game.\(game.id.uuidString).2099-12-\($0)" })
                for (request, schedule) in zip(center.requests, expected) {
                    let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
                    #expect(trigger.nextTriggerDate() == schedule.fireDate)
                    #expect(!trigger.repeats)
                    #expect(request.content.title == game.name)
                    #expect(request.content.body == "デイリー残り1件、ウィークリー残り0件")
                }
            }
            #expect(center.cancellationCountsAtAdd == [1, 1, 1, 2, 2, 2])
        }
    }

    @Test func turningOffGameNotificationsRemovesOnlyThatGamesRequests() async throws {
        try await withDefaults { defaults, _ in
            let settings = NotificationSettingsStore(defaults: defaults)
            settings.isEnabled = true
            let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
            let now = try #require(ISO8601DateFormatter().date(from: "2099-12-05T05:00:00+09:00"))
            let calendar = Calendar(identifier: .gregorian)
            let first = try Game(name: "通知オン", sortOrder: 0)
            let second = try Game(name: "通知切替", sortOrder: 1)
            first.tasks = [try TaskItem(title: "日次", game: first, sortOrder: 0)]
            second.tasks = [try TaskItem(title: "日次", game: second, sortOrder: 0)]
            let center = FakeCenter(status: .authorized)
            let scheduler = NotificationScheduler(center: center)
            let games = { [first, second].map(NotificationScheduleInput.game) }

            await scheduler.refresh(settings: settings, games: games, now: { now },
                                    calendar: calendar, timeZone: zone)
            #expect(center.requests.count == 6)
            let expected = center.requests.filter { $0.content.title == first.name }.map(\.identifier)
            #expect(expected.count == 3)

            second.notificationsEnabled = false
            await scheduler.refresh(settings: settings, games: games, now: { now },
                                    calendar: calendar, timeZone: zone)
            #expect(center.cancellations == 2)
            #expect(center.requests.map(\.identifier) == expected)
        }
    }

    @Test func registrationFailureAllowsRemainingRequests() async throws {
        try await withDefaults { defaults, _ in
            let settings = NotificationSettingsStore(defaults: defaults)
            settings.isEnabled = true
            let reset = GameDayCalculator.ResetTime(hour: 5, minute: 0)
            let game = NotificationScheduleCalculator.Game(
                id: UUID(), name: "テストゲーム", isActive: true, dailyReset: reset,
                tasks: [.init(recurrence: .daily(reset), isEnabled: true, completedPeriodKeys: [])]
            )
            let center = FakeCenter(status: .authorized)
            center.rejectFirstRequest = true
            await NotificationScheduler(center: center).refresh(settings: settings, games: { [game] })
            #expect(center.cancellationCountsAtAdd == [1, 1, 1])
            #expect(center.requests.count == 2)
        }
    }

    @Test func modelInputUsesEffectiveResetAndSavedCompletionKeys() throws {
        let schema = Schema([Game.self, TaskItem.self, CompletionRecord.self, GameImageRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let game = try Game(name: "テストゲーム", sortOrder: 0)
        context.insert(game)
        let daily = try TaskItem(title: "日次", game: game, sortOrder: 0)
        let weekly = try TaskItem(title: "週次", game: game, sortOrder: 1, kind: .weekly, isEnabled: false)
        daily.setCustomReset(time: .init(hour: 20, minute: 15), weekday: nil)
        weekly.setCustomReset(time: .init(hour: 4, minute: 30), weekday: 7)
        context.insert(daily)
        context.insert(weekly)
        context.insert(CompletionRecord(task: daily, periodKey: "2026-12-04", completedAt: .now))
        context.insert(CompletionRecord(task: weekly, periodKey: "2026-11-28", completedAt: .now))
        try context.save()

        let input = NotificationScheduleInput.game(game)
        #expect(input.id == game.id)
        #expect(input.tasks.count == 2)
        let dailyInput = try #require(input.tasks.first { $0.isEnabled })
        let weeklyInput = try #require(input.tasks.first { !$0.isEnabled })
        guard case .daily(let dailyReset) = dailyInput.recurrence,
              case .weekly(let weekday, let weeklyReset) = weeklyInput.recurrence
        else {
            Issue.record("日次と週次をそれぞれの recurrence に変換する")
            return
        }
        #expect(dailyReset == .init(hour: 20, minute: 15))
        #expect(weekday == 7)
        #expect(weeklyReset == .init(hour: 4, minute: 30))
        #expect(dailyInput.completedPeriodKeys == ["2026-12-04"])
        #expect(weeklyInput.completedPeriodKeys == ["2026-11-28"])
    }
}
