import Foundation
import Testing
import AppCore

struct SinglePeriodTests {
    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private func check(
        zone: String, reset: GameDayCalculator.ResetTime, weekday: Int,
        boundary: String, dailyEnd: String, weeklyEnd: String,
        dailyBefore: String, weeklyBefore: String, key: String
    ) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        let start = try instant(boundary)
        for (day, end, beforeKey) in [(nil as Int?, dailyEnd, dailyBefore), (weekday, weeklyEnd, weeklyBefore)] {
            func calculate(_ date: Date) throws -> GameDayCalculator.Period {
                try #require(GameDayCalculator.period(
                    now: date, resetWeekday: day, reset: reset,
                    calendar: Calendar(identifier: .gregorian), timeZone: timeZone
                ))
            }
            let before = try calculate(start.addingTimeInterval(-1))
            let at = try calculate(start)
            let after = try calculate(start.addingTimeInterval(1))
            #expect(before.key == beforeKey)
            #expect(before.end == start)
            #expect(at.start == start)
            #expect(at.end == (try instant(end)))
            #expect(at.key == key)
            #expect(after == at)
        }
    }

    @Test func dailyAndWeeklyBoundaryAtNewYear() throws {
        try check(zone: "Asia/Tokyo", reset: .init(hour: 0, minute: 0), weekday: 5,
                  boundary: "2025-12-31T15:00:00Z", dailyEnd: "2026-01-01T15:00:00Z",
                  weeklyEnd: "2026-01-07T15:00:00Z", dailyBefore: "2025-12-31",
                  weeklyBefore: "2025-12-25", key: "2026-01-01")
    }

    @Test func dailyAndWeeklySpringGap() throws {
        try check(zone: "America/New_York", reset: .init(hour: 2, minute: 30), weekday: 1,
                  boundary: "2026-03-08T07:00:00Z", dailyEnd: "2026-03-09T06:30:00Z",
                  weeklyEnd: "2026-03-15T06:30:00Z", dailyBefore: "2026-03-07",
                  weeklyBefore: "2026-03-01", key: "2026-03-08")
    }

    @Test func dailyAndWeeklyAutumnRepeat() throws {
        try check(zone: "America/New_York", reset: .init(hour: 1, minute: 30), weekday: 1,
                  boundary: "2026-11-01T05:30:00Z", dailyEnd: "2026-11-02T06:30:00Z",
                  weeklyEnd: "2026-11-08T06:30:00Z", dailyBefore: "2026-10-31",
                  weeklyBefore: "2026-10-25", key: "2026-11-01")
        let timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let repeated = try #require(GameDayCalculator.period(
            now: instant("2026-11-01T06:30:00Z"), resetWeekday: nil,
            reset: .init(hour: 1, minute: 30), calendar: Calendar(identifier: .gregorian), timeZone: timeZone
        ))
        #expect(repeated.start == (try instant("2026-11-01T05:30:00Z")))
        #expect(repeated.end.timeIntervalSince(repeated.start) == 25 * 3600)
    }

    @Test func singlePeriodsMatchExistingAPIWithExplicitTimeZone() throws {
        let timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let daily = GameDayCalculator.ResetTime(hour: 5, minute: 0)
        let weekly = GameDayCalculator.ResetTime(hour: 4, minute: 0)
        for value in ["2024-02-29T20:00:00Z", "2026-11-15T18:59:59Z", "2026-11-15T19:00:00Z"] {
            let now = try instant(value)
            let both = try #require(GameDayCalculator.periods(
                now: now, dailyReset: daily, weeklyResetWeekday: 2, weeklyReset: weekly,
                calendar: calendar, timeZone: timeZone
            ))
            #expect(GameDayCalculator.period(now: now, resetWeekday: nil, reset: daily,
                                             calendar: calendar, timeZone: timeZone) == both.daily)
            #expect(GameDayCalculator.period(now: now, resetWeekday: 2, reset: weekly,
                                             calendar: calendar, timeZone: timeZone) == both.weekly)
        }
    }
}
