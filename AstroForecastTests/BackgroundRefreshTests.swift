// AstroForecastTests/BackgroundRefreshTests.swift
//
// Purpose:
//   Tests for the background evening check: refreshing the forecast and scheduling or withdrawing the
//   alert.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

#if os(iOS)
import AstroForecastKit
import CoreLocation
import Foundation
import Testing
import UserNotifications
@testable import AstroForecast

/// Tests for Background Refresh.
@MainActor
struct BackgroundRefreshTests {
    /// A location source with access denied.
    private final class StaticLocation: LocationProviding {
        /// Location access: denied.
        var authorization: CLAuthorizationStatus = .denied
        /// Never authorized.
        var isAuthorized: Bool { false }
        /// Does nothing.
        func requestWhenInUse() {}
        /// - Returns: Never a fix.
        func currentCoordinate() async -> Coordinate? { nil }
        /// - Parameter coordinate: Ignored.
        /// - Returns: Never a name.
        func placeName(for coordinate: Coordinate) async -> String? { nil }
    }

    /// An app model on the harness.
    /// - Parameters:
    ///   - h: The harness.
    ///   - center: The notification center; a new fake by default.
    /// - Returns: The model.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Tonight is overcast and tomorrow clear and moonless: with the option on, the check announces tomorrow
    /// as the week's best night (once), and nothing for tonight.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func checkAnnouncesTheBestNightOfTheWeek() async throws {
        let h = try CloudyThenClear.harness()
        let model = makeModel(h)
        h.places.add(h.london)
        model.settings.notificationRule = NotificationRule(
            enabled: true, placeID: h.london.id, scoreKind: .deepSky, threshold: .good, bestNightOfWeek: true
        )
        let center = FakeNotificationCenter()

        try await BackgroundRefresh.check(appModel: model, center: center, now: CloudyThenClear.afternoon)
        let request = try #require(center.requests.first)
        #expect(center.requests.count == 1)
        #expect(request.identifier == "best-\(h.london.id.uuidString)-2026-12-10")
        #expect(model.settings.sentNightKeys == [request.identifier])

        try await BackgroundRefresh.check(appModel: model, center: center, now: CloudyThenClear.afternoon)
        #expect(center.requests.count == 1)
    }

    /// Without the option the same forecast alerts nothing: tonight is overcast.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func checkLeavesTheBestNightOutUnlessAsked() async throws {
        let h = try CloudyThenClear.harness()
        let model = makeModel(h)
        h.places.add(h.london)
        model.settings.notificationRule = NotificationRule(
            enabled: true, placeID: h.london.id, scoreKind: .deepSky, threshold: .good
        )
        let center = FakeNotificationCenter()
        try await BackgroundRefresh.check(appModel: model, center: center, now: CloudyThenClear.afternoon)
        #expect(center.requests.isEmpty)
    }

    /// Test: Check does nothing when disabled.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func earliestBeginIsAnHourBeforeNextTarget() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        /// A London time in December 2026.
        /// - Parameters:
        ///   - day: The day of the month (1 to 31).
        ///   - hour: The hour (0 to 23).
        ///   - minute: The minute (0 to 59); 0 by default.
        /// - Returns: The date.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
        await model.alertRuleChanged(now: enabledAt).value
        let first = try #require(center.pending.values.first)
        let trigger = try #require(first.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.hour == target.hour && trigger.dateComponents.minute == target.minute)
        #expect(model.settings.sentNightKeys == [first.identifier])

        model.settings.notificationRule.scoreKind = .deepSky
        await model.alertRuleChanged(now: enabledAt.addingTimeInterval(300)).value
        #expect(center.pending.count == 1)
        #expect(center.pending[first.identifier] != nil)
        #expect(center.removedIdentifiers == [first.identifier])
        #expect(model.settings.sentNightKeys == [first.identifier])
    }

    /// The alert follows the Moon setting: under a full Moon a deep-sky Excellent rule does not alert,
    /// and ignoring the Moon re-runs tonight's check, which now alerts, from the cached forecast.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func ignoringTheMoonRechecksTonight() async throws {
        let h = try MoonlitLondon.harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        let now = h.clock.now
        let target = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(1800))
        model.settings.notificationRule = NotificationRule(
            enabled: true, placeID: h.london.id, scoreKind: .deepSky, threshold: .excellent,
            hour: target.hour!, minute: target.minute!
        )
        await model.alertRuleChanged(now: now).value
        #expect(center.requests.isEmpty)

        model.settings.ignoreMoonForDeepSky = true
        await model.scoringOptionsChanged(now: now).value
        #expect(h.viewModel.scoringOptions == ScoringOptions(ignoreMoon: true))
        let request = try #require(center.pending.values.first)
        #expect(request.content.body.contains("Excellent"))
        #expect(model.settings.sentNightKeys == [request.identifier])
        #expect(h.fetcher.callCount == 0)
    }

    /// A rule edited while the check is fetching leaves that check to the edit: the old rule
    /// schedules nothing.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func checkSkipsWhenRuleChangesDuringFetch() async throws {
        let h = try Harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        model.settings.notificationRule = NotificationRule(enabled: true, placeID: h.london.id, threshold: .bad)
        h.fetcher.setGating(true)
        let check = Task { try await BackgroundRefresh.check(appModel: model, center: center, now: h.clock.now) }
        try await waitUntil { h.fetcher.heldCount == 2 }
        model.settings.notificationRule.scoreKind = .deepSky
        h.fetcher.releaseHeld()
        try await check.value
        #expect(center.requests.isEmpty)
        #expect(model.settings.sentNightKeys.isEmpty)
    }

    /// A rule edited while the alert is being added withdraws that alert and records nothing.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func checkWithdrawsAlertWhenRuleChangesWhileAdding() async throws {
        let h = try Harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        model.settings.notificationRule = NotificationRule(enabled: true, placeID: h.london.id, threshold: .bad)
        center.setAfterAdd { model.settings.notificationRule.scoreKind = .deepSky }
        try await BackgroundRefresh.check(appModel: model, center: center, now: h.clock.now)
        #expect(center.requests.count == 1)
        #expect(center.pending.isEmpty)
        #expect(model.settings.sentNightKeys.isEmpty)
    }

    /// Turning the alert off while tonight's check is fetching schedules nothing.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func disablingMidFetchSchedulesNothing() async throws {
        let h = try Harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        h.fetcher.setGating(true)
        model.settings.notificationRule = NotificationRule(enabled: true, placeID: h.london.id, threshold: .bad)
        let enabling = model.alertRuleChanged(now: h.clock.now)
        try await waitUntil { h.fetcher.heldCount == 2 }
        model.settings.notificationRule.enabled = false
        let disabling = model.alertRuleChanged(now: h.clock.now)
        h.fetcher.setGating(false)
        h.fetcher.releaseHeld()
        await enabling.value
        await disabling.value
        #expect(center.requests.isEmpty)
        #expect(model.settings.sentNightKeys.isEmpty)
    }

    /// Two quick edits of the time leave exactly one alert, at the second time.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func rapidEditsLeaveOneAlertAtTheFinalTime() async throws {
        let h = try Harness()
        let center = FakeNotificationCenter()
        let model = makeModel(h, center: center)
        h.places.add(h.london)
        let now = h.clock.now
        /// An enabled rule due some minutes from now.
        /// - Parameter minutes: Minutes from now; negative for the past.
        /// - Returns: The rule and its time of day.
        func rule(after minutes: Double) -> (NotificationRule, DateComponents) {
            let target = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(minutes * 60))
            let rule = NotificationRule(
                enabled: true, placeID: h.london.id, threshold: .bad, hour: target.hour!, minute: target.minute!
            )
            return (rule, target)
        }
        h.fetcher.setGating(true)
        model.settings.notificationRule = rule(after: 30).0
        let firstEdit = model.alertRuleChanged(now: now)
        try await waitUntil { h.fetcher.heldCount == 2 }
        let (finalRule, finalTarget) = rule(after: 45)
        model.settings.notificationRule = finalRule
        let secondEdit = model.alertRuleChanged(now: now)
        h.fetcher.setGating(false)
        h.fetcher.releaseHeld()
        await firstEdit.value
        await secondEdit.value

        #expect(center.pending.count == 1)
        let request = try #require(center.pending.values.first)
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.hour == finalTarget.hour && trigger.dateComponents.minute == finalTarget.minute)
        #expect(model.settings.sentNightKeys == [request.identifier])
    }
}

#endif
