import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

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
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "BackgroundRefreshTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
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

    /// The run may start an hour before the target time. Once today's lead hour has begun, the next
    /// run is tomorrow's, so the earliest begin date is never in the past.
    @Test func earliestBeginIsAnHourBeforeNextTarget() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let rule = NotificationRule(enabled: true, hour: 16, minute: 30)
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 10), calendar: calendar) == at(9, 15, 30))
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 15, 29), calendar: calendar) == at(9, 15, 30))
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 15, 45), calendar: calendar) == at(10, 15, 30))
        #expect(BackgroundRefresh.earliestBeginDate(rule: rule, now: at(9, 17), calendar: calendar) == at(10, 15, 30))
    }
}
