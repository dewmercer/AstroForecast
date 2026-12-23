// AstroForecast/Settings/AppSettings.swift
//
// Purpose:
//   The app's settings (units, time display, clock, weather model, Moon, observing options, evening
//   alert, selected place), saved on every change, and the record of alerts already sent.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation
import UserNotifications

/// The user's display and notification choices, saved in `UserDefaults` on every change.
/// Views read units and the display time zone from here and nowhere else.
@MainActor @Observable
final class AppSettings {
    /// nil follows the region ("Automatic").
    var temperatureUnit: UnitTemperature? {
        didSet { defaults.set(temperatureUnit.flatMap(UnitKeys.key(for:)), forKey: Key.temperatureUnit) }
    }
    /// nil follows the region ("Automatic"). Applies to surface wind and the jet stream.
    var speedUnit: UnitSpeed? {
        didSet { defaults.set(speedUnit.flatMap(UnitKeys.key(for:)), forKey: Key.speedUnit) }
    }
    /// How coordinates are shown.
    var coordinateFormat: CoordinateFormat {
        didSet { defaults.set(coordinateFormat.rawValue, forKey: Key.coordinateFormat) }
    }
    /// Local or UTC times.
    var timeDisplay: TimeDisplay {
        didSet { defaults.set(timeDisplay.rawValue, forKey: Key.timeDisplay) }
    }
    /// The Open-Meteo model forecasts come from; best match fills any other model's gaps.
    var weatherModel: WeatherModel {
        didSet { defaults.set(weatherModel.rawValue, forKey: Key.weatherModel) }
    }
    /// nil follows the device's 12- or 24-hour setting.
    var clock: ClockFormat? {
        didSet { defaults.set(clock?.rawValue, forKey: Key.clock) }
    }
    /// Rate deep sky by twilight alone, e.g. for narrowband imaging. Off by default. Like a rule edit,
    /// a change withdraws the pending alert and forgets the nights already notified.
    var ignoreMoonForDeepSky: Bool {
        didSet {
            guard ignoreMoonForDeepSky != oldValue else { return }
            defaults.set(ignoreMoonForDeepSky, forKey: Key.ignoreMoonForDeepSky)
            withdrawAlerts()
        }
    }
    /// Look up each new place's Bortle class on lightpollutionmap.info (and follow the current location). On by
    /// default; off leaves every place's class to the user.
    var autoBortle: Bool {
        didSet {
            guard autoBortle != oldValue else { return }
            defaults.set(autoBortle, forKey: Key.autoBortle)
        }
    }
    /// The observation windows, whether twilight counts and the run of hours a night is scored by. Like the
    /// Moon setting, a change withdraws the pending alert and forgets the nights already notified.
    var nightRating: NightRatingOptions {
        didSet {
            guard nightRating != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(nightRating), forKey: Key.nightRating)
            withdrawAlerts()
        }
    }
    /// Any change (on/off, place, score, threshold, time) withdraws the pending alert and forgets the
    /// nights already notified, so the new rule can alert tonight.
    var notificationRule: NotificationRule {
        didSet {
            guard notificationRule != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(notificationRule), forKey: Key.notificationRule)
            withdrawAlerts()
        }
    }

    /// The place last viewed, so the app reopens on it. nil means the default (see `ForecastViewModel`).
    var selectedPlaceID: UUID? {
        didSet {
            guard selectedPlaceID != oldValue else { return }
            defaults.set(selectedPlaceID?.uuidString, forKey: Key.selectedPlaceID)
        }
    }

    /// Whether the user has read (pressed Continue on) the screen explaining that location access was refused.
    /// Not a choice on the Settings screen, so `resetToDefaults()` keeps it.
    var hasSeenLocationNotice: Bool {
        didSet { defaults.set(hasSeenLocationNotice, forKey: Key.hasSeenLocationNotice) }
    }

    /// Nights already notified, oldest first; only the latest `sentKeyLimit` are kept.
    @ObservationIgnored private var sentKeys: [String] {
        didSet { defaults.set(sentKeys, forKey: Key.sentNightKeys) }
    }

    /// Where the settings are saved.
    @ObservationIgnored private let defaults: UserDefaults
    /// The locale automatic units follow.
    @ObservationIgnored private let locale: Locale
    /// The notification center alerts are withdrawn from.
    @ObservationIgnored let notificationCenter: NotificationCenterProtocol

    /// How many sent-alert keys are kept.
    private static let sentKeyLimit = 14

    /// The keys the settings are saved under. `SharedStorageMigration` copies all of them.
    typealias Key = SettingsKey

    /// The units offered in Settings, with the keys they are saved under.
    /// The temperature units offered.
    static let temperatureUnits = UnitKeys.temperatureUnits
    /// The wind-speed units offered.
    static let speedUnits = UnitKeys.speedUnits

    /// Loads the settings.
    /// - Parameters:
    ///   - defaults: Where they are saved; the standard defaults by default.
    ///   - locale: The locale automatic units follow; the current one by default.
    ///   - notificationCenter: The notification center; the current one by default.
    init(
        defaults: UserDefaults = .standard, locale: Locale = .current,
        notificationCenter: NotificationCenterProtocol = UNUserNotificationCenter.current()
    ) {
        self.defaults = defaults
        self.locale = locale
        self.notificationCenter = notificationCenter
        temperatureUnit = UnitKeys.temperatureUnit(forKey: defaults.string(forKey: Key.temperatureUnit))
        speedUnit = UnitKeys.speedUnit(forKey: defaults.string(forKey: Key.speedUnit))
        coordinateFormat = defaults.string(forKey: Key.coordinateFormat).flatMap(CoordinateFormat.init) ?? .decimal
        timeDisplay = defaults.string(forKey: Key.timeDisplay).flatMap(TimeDisplay.init) ?? .local
        clock = defaults.string(forKey: Key.clock).flatMap(ClockFormat.init)
        weatherModel = defaults.string(forKey: Key.weatherModel).flatMap(WeatherModel.init) ?? .bestMatch
        ignoreMoonForDeepSky = defaults.bool(forKey: Key.ignoreMoonForDeepSky)
        autoBortle = defaults.object(forKey: Key.autoBortle) as? Bool ?? true
        nightRating = NightRatingOptions.saved(in: defaults)
        notificationRule = defaults.data(forKey: Key.notificationRule)
            .flatMap { try? JSONDecoder().decode(NotificationRule.self, from: $0) } ?? NotificationRule()
        sentKeys = defaults.stringArray(forKey: Key.sentNightKeys) ?? []
        hasSeenLocationNotice = defaults.bool(forKey: Key.hasSeenLocationNotice)
        selectedPlaceID = defaults.string(forKey: Key.selectedPlaceID).flatMap(UUID.init(uuidString:))
    }

    /// The temperature unit to show, resolving Automatic.
    var resolvedTemperatureUnit: UnitTemperature {
        UnitKeys.resolved(temperatureUnit, locale: locale)
    }

    /// The wind-speed unit to show, resolving Automatic.
    var resolvedSpeedUnit: UnitSpeed {
        UnitKeys.resolved(speedUnit, locale: locale)
    }

    /// The zone to show a place's times in. Nights themselves are always computed in the place's zone.
    /// - Parameter placeTimeZone: The place's time zone.
    /// - Returns: The zone to show times in.
    func displayTimeZone(for placeTimeZone: TimeZone) -> TimeZone {
        timeDisplay.timeZone(for: placeTimeZone)
    }

    /// How the forecast and the evening check score hours.
    var scoringOptions: ScoringOptions {
        ScoringOptions(ignoreMoon: ignoreMoonForDeepSky, night: nightRating)
    }

    /// Puts every choice on the Settings screen back to its default: units, time display, clock, weather model,
    /// the Moon, observing and the evening alert (which turns it off). Places, the observing log and the place
    /// last viewed are kept. Each change saves and, where it affects scores, withdraws alerts as an edit does.
    func resetToDefaults() {
        temperatureUnit = nil
        speedUnit = nil
        coordinateFormat = .decimal
        timeDisplay = .local
        clock = nil
        weatherModel = .bestMatch
        ignoreMoonForDeepSky = false
        autoBortle = true
        nightRating = NightRatingOptions()
        notificationRule = NotificationRule()
    }

    // MARK: Notifications

    /// The keys of the alerts already sent.
    var sentNightKeys: Set<String> { Set(sentKeys) }

    /// Withdraws the pending alert and forgets the nights already notified, so tonight is checked afresh.
    private func withdrawAlerts() {
        notificationCenter.removePendingNotificationRequests(withIdentifiers: sentKeys)
        sentKeys = []
    }

    /// Remembers a sent alert, keeping the latest `sentKeyLimit`.
    /// - Parameter nightKey: The alert's key.
    func recordSent(_ nightKey: String) {
        guard !sentKeys.contains(nightKey) else { return }
        sentKeys = Array((sentKeys + [nightKey]).suffix(Self.sentKeyLimit))
    }

    /// Asks for notification permission and turns the rule on only if it is granted. Returns whether it was.
    /// - Returns: True when permission was granted.
    func enableNotifications() async -> Bool {
        let granted = (try? await notificationCenter.requestAuthorization()) ?? false
        notificationRule.enabled = granted
        return granted
    }
}
