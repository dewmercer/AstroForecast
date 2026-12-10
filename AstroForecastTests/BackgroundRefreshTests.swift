import AstroForecastKit
import CoreLocation
import Foundation
import Testing
import UserNotifications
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

    private func makeModel(_ h: Harness, center: FakeNotificationCenter = FakeNotificationCenter()) -> AppModel {
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "BackgroundRefreshTests-\(UUID().uuidString)")!,
            notificationCenter: center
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

    /// Turning the alert on half an hour before its time schedules tonight's alert at that time; a
    /// second edit five minutes later replaces it rather than adding another.
    @Test func editingTheRuleChecksTonightAtOnce() async throws {
        let h = try Harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        let enabledAt = h.clock.now
        let target = Calendar.current.dateComponents([.hour, .minute], from: enabledAt.addingTimeInterval(1800))

        model.settings.notificationRule = NotificationRule(
            enabled: true, placeID: h.london.id, threshold: .bad, hour: target.hour!, minute: target.minute!
        )
        await model.alertRuleChanged(now: enabledAt)
        let first = try #require(center.pending.values.first)
        let trigger = try #require(first.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.hour == target.hour && trigger.dateComponents.minute == target.minute)
        #expect(model.settings.sentNightKeys == [first.identifier])

        model.settings.notificationRule.scoreKind = .deepSky
        await model.alertRuleChanged(now: enabledAt.addingTimeInterval(300))
        #expect(center.pending.count == 1)
        #expect(center.pending[first.identifier] != nil)
        #expect(center.removedIdentifiers == [first.identifier])
        #expect(model.settings.sentNightKeys == [first.identifier])
    }
}
