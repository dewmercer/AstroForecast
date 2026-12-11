#if os(iOS)
import AstroForecastKit
import Foundation
import Testing
import UserNotifications
@testable import AstroForecast

struct NotificationSchedulerTests {
    private let london = TimeZone(identifier: "Europe/London")!
    private let gb = Locale(identifier: "en_GB")

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        return calendar
    }

    private func date(_ hour: Int, in timeZone: TimeZone? = nil, day: Int = 9) -> Date {
        var calendar = calendar
        if let timeZone { calendar.timeZone = timeZone }
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private var decision: NotificationDecision {
        NotificationDecision(
            kind: .planetary, rating: .good,
            window: DateInterval(start: date(1, day: 10), end: date(4, day: 10)), nightKey: "night-key"
        )
    }

    private func schedule(
        now: Date, timeZone: TimeZone? = nil, device: TimeZone? = nil, center: FakeNotificationCenter
    ) async throws -> UNNotificationRequest {
        var calendar = calendar
        if let device { calendar.timeZone = device }
        let scheduled = try await NotificationScheduler(calendar: calendar, locale: gb).scheduleIfNeeded(
            decision: decision, placeName: "Home", rule: NotificationRule(enabled: true, hour: 16, minute: 0),
            now: now, displayTimeZone: timeZone ?? london, center: center
        )
        #expect(scheduled)
        return try #require(center.requests.first)
    }

    @Test func schedulesAtTargetTimeWhenAhead() async throws {
        let request = try await schedule(now: date(10), center: FakeNotificationCenter())
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.hour == 16)
        #expect(trigger.dateComponents.minute == 0)
        #expect(trigger.dateComponents.day == 9)
        #expect(!trigger.repeats)
        #expect(request.identifier == "night-key")
    }

    @Test func deliversImmediatelyWhenPast() async throws {
        let request = try await schedule(now: date(17), center: FakeNotificationCenter())
        #expect(request.trigger == nil)
    }

    @Test func bodyStatesScoreWindowAndPlace() async throws {
        let request = try await schedule(now: date(10), center: FakeNotificationCenter())
        #expect(request.content.body == "Planetary: Good 01:00–04:00 · Home")
    }

    /// The week's best night names its date.
    @Test func bestNightNamesTheNight() async throws {
        let center = FakeNotificationCenter()
        let best = NotificationDecision(
            kind: .deepSky, rating: .excellent,
            window: DateInterval(start: date(22, day: 12), end: date(4, day: 13)), nightKey: "best-key",
            eveningDate: DateComponents(year: 2026, month: 12, day: 12)
        )
        let scheduled = try await NotificationScheduler(calendar: calendar, locale: gb).scheduleIfNeeded(
            decision: best, isBestNight: true, placeName: "Home",
            rule: NotificationRule(enabled: true, hour: 16, minute: 0), now: date(10), displayTimeZone: london,
            center: center
        )
        #expect(scheduled)
        let request = try #require(center.requests.first)
        #expect(request.identifier == "best-key")
        #expect(request.content.title == "Best night this week")
        #expect(request.content.body == "Sat 12 Dec · Deep sky: Excellent 22:00–04:00 · Home")
    }

    /// The window 01:00–04:00 London is 10:00–13:00 in Tokyo. Seen from a device in London, the
    /// times carry Tokyo's abbreviation, as the app labels a place's zone.
    @Test func bodyUsesPlaceZoneAndLabelsIt() async throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let request = try await schedule(now: date(10), timeZone: tokyo, center: FakeNotificationCenter())
        let label = try #require(Formatters.zoneLabelIfDifferent(tokyo, device: london, at: decision.window.start))
        #expect(request.content.body == "Planetary: Good 10:00–13:00 \(label) · Home")
    }

    /// A device in Tokyo showing a Tokyo place's times needs no label.
    @Test func bodyOmitsLabelWhenZoneMatchesDevice() async throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let request = try await schedule(now: date(10), timeZone: tokyo, device: tokyo, center: FakeNotificationCenter())
        #expect(request.content.body == "Planetary: Good 10:00–13:00 · Home")
    }

    /// In UTC mode on a device in New York, the times are labelled UTC.
    @Test func bodyLabelsUTC() async throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        let request = try await schedule(now: date(10), timeZone: .gmt, device: newYork, center: FakeNotificationCenter())
        #expect(request.content.body == "Planetary: Good 01:00–04:00 UTC · Home")
    }
}

extension NotificationSchedulerTests {
    /// A run at 00:30 about the night whose window (21:00–23:30) has ended would alert at 16:00: skip it.
    @Test func skipsWindowOverBeforeDelivery() async throws {
        let ended = NotificationDecision(
            kind: .deepSky, rating: .good,
            window: DateInterval(start: date(21, day: 8), end: date(23, day: 8).addingTimeInterval(1800)),
            nightKey: "ended"
        )
        let now = date(0, day: 9).addingTimeInterval(1800)
        let center = FakeNotificationCenter()
        let scheduled = try await NotificationScheduler(calendar: calendar, locale: gb).scheduleIfNeeded(
            decision: ended, placeName: "Home", rule: NotificationRule(enabled: true, hour: 16, minute: 0),
            now: now, displayTimeZone: london, center: center
        )
        #expect(!scheduled)
        #expect(center.requests.isEmpty)
    }

    /// At 02:00 the 01:00–04:00 window is still running, but the alert would wait for 16:00: skip it.
    @Test func skipsWindowOverBeforeTargetTime() async throws {
        let center = FakeNotificationCenter()
        let scheduled = try await NotificationScheduler(calendar: calendar, locale: gb).scheduleIfNeeded(
            decision: decision, placeName: "Home", rule: NotificationRule(enabled: true, hour: 16, minute: 0),
            now: date(2, day: 10), displayTimeZone: london, center: center
        )
        #expect(!scheduled)
        #expect(center.requests.isEmpty)
    }
}
#endif
