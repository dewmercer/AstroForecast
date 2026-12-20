// AstroForecastTests/AppSettingsTests.swift
//
// Purpose:
//   Tests for the app settings: defaults, automatic units by region, persistence, the alert rule and
//   reset.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for App Settings.
@MainActor
struct AppSettingsTests {
    /// A unique defaults suite name.
    private let suiteName = "AppSettingsTests-\(UUID().uuidString)"
    /// The test's defaults suite.
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    /// Settings over the test's suite.
    /// - Parameters:
    ///   - locale: The locale; en_GB by default.
    ///   - center: The notification center; a new fake by default.
    /// - Returns: The settings.
    private func makeSettings(
        locale: Locale = Locale(identifier: "en_GB"), center: FakeNotificationCenter = FakeNotificationCenter()
    ) -> AppSettings {
        AppSettings(defaults: defaults, locale: locale, notificationCenter: center)
    }

    /// Test: Automatic Bortle defaults on.
    @Test func autoBortleDefaultsToOn() {
        #expect(makeSettings().autoBortle == true)
    }

    /// Test: Turning automatic Bortle off is saved.
    @Test func autoBortleOffIsSaved() {
        let first = makeSettings()
        first.autoBortle = false
        #expect(makeSettings().autoBortle == false)
    }

    /// Test: Turning automatic Bortle back on is saved.
    @Test func autoBortleOnAfterOffIsSaved() {
        let first = makeSettings()
        first.autoBortle = false
        first.autoBortle = true
        #expect(makeSettings().autoBortle == true)
    }

    /// Test: Resetting to defaults turns automatic Bortle on.
    @Test func resetTurnsAutoBortleOn() {
        let settings = makeSettings()
        settings.autoBortle = false
        settings.resetToDefaults()
        #expect(settings.autoBortle == true)
    }

    /// Test: Rule defaults off.
    @Test func ruleDefaultsOff() {
        #expect(makeSettings().notificationRule.enabled == false)
    }

    /// Test: Rule persists.
    @Test func rulePersists() {
        let placeID = UUID()
        let settings = makeSettings()
        settings.notificationRule = NotificationRule(
            enabled: true, placeID: placeID, scoreKind: .deepSky, threshold: .excellent, hour: 17, minute: 30
        )
        let reloaded = makeSettings()
        #expect(reloaded.notificationRule == NotificationRule(
            enabled: true, placeID: placeID, scoreKind: .deepSky, threshold: .excellent, hour: 17, minute: 30
        ))
    }

    /// Test: Display choices persist.
    @Test func displayChoicesPersist() {
        let settings = makeSettings()
        settings.temperatureUnit = .fahrenheit
        settings.speedUnit = .knots
        settings.coordinateFormat = .degreesMinutesSeconds
        settings.timeDisplay = .utc
        let reloaded = makeSettings()
        #expect(reloaded.temperatureUnit == .fahrenheit)
        #expect(reloaded.speedUnit == .knots)
        #expect(reloaded.coordinateFormat == .degreesMinutesSeconds)
        #expect(reloaded.timeDisplay == .utc)
    }

    /// Test: Weather model persists.
    @Test func weatherModelPersists() {
        let storage = TestStorage()
        let settings = AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter())
        #expect(settings.weatherModel == .bestMatch)
        settings.weatherModel = .ukmo
        #expect(AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter()).weatherModel == .ukmo)
    }

    /// Test: Clock persists.
    @Test func clockPersists() {
        let storage = TestStorage()
        let settings = AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter())
        #expect(settings.clock == nil)
        settings.clock = .twentyFourHour
        #expect(AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter()).clock == .twentyFourHour)
        settings.clock = nil
        #expect(AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter()).clock == nil)
    }

    /// Test: Selected place persists.
    @Test func selectedPlacePersists() {
        let id = UUID()
        let settings = makeSettings()
        #expect(settings.selectedPlaceID == nil)
        settings.selectedPlaceID = id
        #expect(makeSettings().selectedPlaceID == id)
        settings.selectedPlaceID = nil
        #expect(makeSettings().selectedPlaceID == nil)
    }

    /// Test: Sent night keys keep the latest fourteen.
    @Test func sentNightKeysKeepTheLatestFourteen() {
        let settings = makeSettings()
        for day in 1...20 { settings.recordSent("key-\(day)") }
        let reloaded = makeSettings()
        #expect(reloaded.sentNightKeys == Set((7...20).map { "key-\($0)" }))
    }

    /// Test: Automatic units follow region.
    /// - Parameters:
    ///   - identifier: The locale's identifier.
    ///   - temperature: The expected temperature unit.
    ///   - speed: The expected speed unit.
    @Test(arguments: [
        ("en_US", UnitTemperature.fahrenheit, UnitSpeed.milesPerHour),
        ("en_GB", UnitTemperature.celsius, UnitSpeed.milesPerHour),
        ("fr_FR", UnitTemperature.celsius, UnitSpeed.kilometersPerHour),
    ])
    func automaticUnitsFollowRegion(identifier: String, temperature: UnitTemperature, speed: UnitSpeed) {
        let settings = makeSettings(locale: Locale(identifier: identifier))
        #expect(settings.temperatureUnit == nil)
        #expect(settings.speedUnit == nil)
        #expect(settings.resolvedTemperatureUnit == temperature)
        #expect(settings.resolvedSpeedUnit == speed)
    }

    /// Test: Chosen unit overrides region.
    @Test func chosenUnitOverridesRegion() {
        let settings = makeSettings(locale: Locale(identifier: "en_US"))
        settings.speedUnit = .metersPerSecond
        settings.temperatureUnit = .celsius
        #expect(settings.resolvedSpeedUnit == .metersPerSecond)
        #expect(settings.resolvedTemperatureUnit == .celsius)
    }

    /// Local shows the place's zone; UTC renders a Tokyo 21:00-local hour as "12:00".
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func utcDisplayRendersTimesInUTC() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 21)))
        let gb = Locale(identifier: "en_GB")

        let settings = makeSettings()
        #expect(Formatters.time(date, in: settings.displayTimeZone(for: tokyo), locale: gb) == "21:00")
        settings.timeDisplay = .utc
        #expect(Formatters.time(date, in: settings.displayTimeZone(for: tokyo), locale: gb) == "12:00")
    }

    /// Test: Enabling with permission turns rule on.
    @Test func enablingWithPermissionTurnsRuleOn() async {
        let settings = makeSettings(center: FakeNotificationCenter(grants: true))
        let granted = await settings.enableNotifications()
        #expect(granted)
        #expect(settings.notificationRule.enabled)
    }

    /// Test: Denied permission leaves rule off.
    @Test func deniedPermissionLeavesRuleOff() async {
        let settings = makeSettings(center: FakeNotificationCenter(grants: false))
        let granted = await settings.enableNotifications()
        #expect(!granted)
        #expect(settings.notificationRule.enabled == false)
    }

    /// Any rule change withdraws the pending alert and forgets tonight's sent key, so the new rule
    /// can alert tonight.
    /// - Parameter change: Which part of the rule changes.
    @Test(arguments: ["threshold", "off", "place", "score", "time"])
    func ruleChangeWithdrawsTonightsAlert(change: String) {
        let center = FakeNotificationCenter()
        let settings = makeSettings(center: center)
        settings.notificationRule = NotificationRule(enabled: true)
        settings.recordSent("tonight")

        switch change {
        case "threshold": settings.notificationRule.threshold = .excellent
        case "off": settings.notificationRule.enabled = false
        case "place": settings.notificationRule.placeID = UUID()
        case "score": settings.notificationRule.scoreKind = .planetary
        default: settings.notificationRule.hour = 18
        }

        #expect(center.removedIdentifiers == ["tonight"])
        #expect(settings.sentNightKeys.isEmpty)
        #expect(makeSettings().sentNightKeys.isEmpty)
    }

    /// Test: Ignore moon defaults off and persists.
    @Test func ignoreMoonDefaultsOffAndPersists() {
        let settings = makeSettings()
        #expect(settings.ignoreMoonForDeepSky == false)
        #expect(settings.scoringOptions == ScoringOptions(ignoreMoon: false))
        settings.ignoreMoonForDeepSky = true
        let reloaded = makeSettings()
        #expect(reloaded.ignoreMoonForDeepSky)
        #expect(reloaded.scoringOptions == ScoringOptions(ignoreMoon: true))
    }

    /// Ignoring the Moon can change tonight's deep-sky score, so it withdraws the pending alert like a rule edit.
    @Test func ignoreMoonChangeWithdrawsTonightsAlert() {
        let center = FakeNotificationCenter()
        let settings = makeSettings(center: center)
        settings.notificationRule = NotificationRule(enabled: true)
        settings.recordSent("tonight")
        settings.ignoreMoonForDeepSky = true
        #expect(center.removedIdentifiers == ["tonight"])
        #expect(settings.sentNightKeys.isEmpty)
        #expect(makeSettings().sentNightKeys.isEmpty)
    }

    /// Test: Night rating defaults and persists.
    @Test func nightRatingDefaultsAndPersists() {
        let settings = makeSettings()
        #expect(settings.nightRating == NightRatingOptions())
        let options = NightRatingOptions(
            windows: [ObservationWindow(startHour: 19, endHour: 24), ObservationWindow(startHour: 4, endHour: 6)],
            ignoreTwilight: true, consecutiveHours: 3
        )
        settings.nightRating = options
        let reloaded = makeSettings()
        #expect(reloaded.nightRating == options)
        #expect(reloaded.scoringOptions == ScoringOptions(night: options))
    }

    /// The windows, twilight and run length change tonight's scores, so an edit withdraws the pending alert.
    @Test func nightRatingChangeWithdrawsTonightsAlert() {
        let center = FakeNotificationCenter()
        let settings = makeSettings(center: center)
        settings.notificationRule = NotificationRule(enabled: true)
        settings.recordSent("tonight")
        settings.nightRating.consecutiveHours = 2
        #expect(center.removedIdentifiers == ["tonight"])
        #expect(settings.sentNightKeys.isEmpty)
    }

    /// Test: Reset restores defaults and keeps the place.
    @Test func resetRestoresDefaultsAndKeepsThePlace() {
        let center = FakeNotificationCenter()
        let settings = makeSettings(center: center)
        let placeID = UUID()
        settings.temperatureUnit = .fahrenheit
        settings.speedUnit = .knots
        settings.coordinateFormat = .degreesMinutesSeconds
        settings.timeDisplay = .utc
        settings.clock = .twelveHour
        settings.weatherModel = .icon
        settings.ignoreMoonForDeepSky = true
        settings.nightRating = NightRatingOptions(ignoreTwilight: true, consecutiveHours: 3)
        settings.notificationRule = NotificationRule(enabled: true, threshold: .excellent)
        settings.selectedPlaceID = placeID
        settings.recordSent("tonight")

        settings.resetToDefaults()

        for reset in [settings, makeSettings()] {
            #expect(reset.temperatureUnit == nil)
            #expect(reset.speedUnit == nil)
            #expect(reset.coordinateFormat == .decimal)
            #expect(reset.timeDisplay == .local)
            #expect(reset.clock == nil)
            #expect(reset.weatherModel == .bestMatch)
            #expect(reset.ignoreMoonForDeepSky == false)
            #expect(reset.nightRating == NightRatingOptions())
            #expect(reset.notificationRule == NotificationRule())
            #expect(reset.selectedPlaceID == placeID)
            #expect(reset.sentNightKeys.isEmpty)
        }
        #expect(center.removedIdentifiers.contains("tonight"))
    }

    /// Test: Unchanged rule keeps sent keys.
    @Test func unchangedRuleKeepsSentKeys() {
        let center = FakeNotificationCenter()
        let settings = makeSettings(center: center)
        settings.notificationRule = NotificationRule(enabled: true)
        settings.recordSent("tonight")
        settings.notificationRule = NotificationRule(enabled: true)
        #expect(settings.sentNightKeys == ["tonight"])
        #expect(center.removedIdentifiers.isEmpty)
    }
}
