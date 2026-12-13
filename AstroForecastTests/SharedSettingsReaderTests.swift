// AstroForecastTests/SharedSettingsReaderTests.swift
//
// Purpose:
//   Tests for reading the shared settings from the App Group, as the widgets do.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Shared Settings Reader.
@MainActor
struct SharedSettingsReaderTests {
    /// What the app writes, the widget's read-only reader reads back, "Automatic" units included.
    @Test func readerMatchesAppSettings() {
        let storage = TestStorage()
        let locale = Locale(identifier: "en_US")
        let settings = AppSettings(defaults: storage.defaults, locale: locale, notificationCenter: FakeNotificationCenter())

        let automatic = SharedSettingsReader(defaults: storage.defaults, locale: locale)
        #expect(automatic.speedUnit == settings.resolvedSpeedUnit)
        #expect(automatic.speedUnit == .milesPerHour)
        #expect(automatic.temperatureUnit == settings.resolvedTemperatureUnit)
        #expect(automatic.temperatureUnit == .fahrenheit)
        #expect(automatic.timeDisplay == .local)
        #expect(automatic.ignoreMoonForDeepSky == false)
        #expect(automatic.selectedPlaceID == nil)
        #expect(automatic.clock == nil)
        #expect(automatic.weatherModel == .bestMatch)
        #expect(automatic.nightRating == NightRatingOptions())

        let id = UUID()
        settings.speedUnit = .knots
        settings.temperatureUnit = .celsius
        settings.timeDisplay = .utc
        settings.ignoreMoonForDeepSky = true
        settings.selectedPlaceID = id
        settings.clock = .twelveHour
        settings.weatherModel = .icon
        settings.nightRating = NightRatingOptions(windows: [ObservationWindow(startHour: 20, endHour: 2)], consecutiveHours: 2)

        let reader = SharedSettingsReader(defaults: storage.defaults, locale: locale)
        #expect(reader.clock == .twelveHour)
        #expect(reader.weatherModel == .icon)
        #expect(reader.speedUnit == settings.resolvedSpeedUnit)
        #expect(reader.speedUnit == .knots)
        #expect(reader.temperatureUnit == settings.resolvedTemperatureUnit)
        #expect(reader.temperatureUnit == .celsius)
        #expect(reader.timeDisplay == settings.timeDisplay)
        #expect(reader.ignoreMoonForDeepSky == settings.ignoreMoonForDeepSky)
        #expect(reader.selectedPlaceID == id)
        #expect(reader.nightRating == settings.nightRating)
    }
}
