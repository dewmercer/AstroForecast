import AstroForecastKit
import CoreLocation
import Foundation
import Testing
import UserNotifications
@testable import AstroForecast

/// Records requests instead of delivering them, and answers the permission prompt with `grants`.
final class FakeNotificationCenter: NotificationCenterProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [UNNotificationRequest] = []
    private let grants: Bool

    init(grants: Bool = true) { self.grants = grants }

    var requests: [UNNotificationRequest] { lock.withLock { _requests } }

    func add(_ request: UNNotificationRequest) async throws {
        lock.withLock { _requests.append(request) }
    }

    func requestAuthorization() async throws -> Bool { grants }
}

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
        now: Date, timeZone: TimeZone? = nil, center: FakeNotificationCenter
    ) async throws -> UNNotificationRequest {
        try await NotificationScheduler(calendar: calendar, locale: gb).scheduleIfNeeded(
            decision: decision, placeName: "Home", rule: NotificationRule(enabled: true, hour: 16, minute: 0),
            now: now, displayTimeZone: timeZone ?? london, center: center
        )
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

    /// The window 01:00–04:00 London is 10:00–13:00 in Tokyo.
    @Test func bodyUsesPlaceZone() async throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let request = try await schedule(now: date(10), timeZone: tokyo, center: FakeNotificationCenter())
        #expect(request.content.body == "Planetary: Good 10:00–13:00 · Home")
    }
}

@MainActor
struct BackgroundRefreshTests {
    private final class StaticLocation: LocationProviding {
        var authorization: CLAuthorizationStatus = .denied
        var isAuthorized: Bool { false }
        func requestWhenInUse() {}
        func currentCoordinate() async -> Coordinate? { nil }
        func placeName(for coordinate: Coordinate) async -> String? { nil }
    }

    private func makeModel(_ h: Harness) -> AppModel {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "BackgroundRefreshTests-\(UUID().uuidString)")!)
        return AppModel(
            places: h.places, location: StaticLocation(), forecast: h.viewModel, client: h.client, settings: settings
        )
    }

    /// With the threshold at Bad, tonight always qualifies: one notification, then none for the same night.
    @Test func checkNotifiesOncePerNight() async throws {
        let h = try Harness()
        let model = makeModel(h)
        h.places.add(h.london)
        model.settings.notificationRule = NotificationRule(enabled: true, placeID: h.london.id, threshold: .bad)
        let center = FakeNotificationCenter()

        try await BackgroundRefresh.check(appModel: model, center: center, now: h.clock.now)
        let request = try #require(center.requests.first)
        #expect(request.content.body.hasSuffix("· London"))
        #expect(model.settings.sentNightKeys.count == 1)

        try await BackgroundRefresh.check(appModel: model, center: center, now: h.clock.now)
        #expect(center.requests.count == 1)
    }

    @Test func checkDoesNothingWhenDisabled() async throws {
        let h = try Harness()
        let model = makeModel(h)
        h.places.add(h.london)
        let center = FakeNotificationCenter()
        try await BackgroundRefresh.check(appModel: model, center: center, now: h.clock.now)
        #expect(center.requests.isEmpty)
        #expect(h.fetcher.callCount == 0)
    }

    /// The run may start an hour before the next target time; once today's target has passed, that is tomorrow's.
    @Test func earliestBeginIsAnHourBeforeNextTarget() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let rule = NotificationRule(enabled: true, hour: 16, minute: 30)
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 10), calendar: calendar) == at(9, 15, 30))
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 17), calendar: calendar) == at(10, 15, 30))
    }
}
