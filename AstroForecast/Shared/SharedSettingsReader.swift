// AstroForecast/Shared/SharedSettingsReader.swift
//
// Purpose:
//   The settings keys, and the read-only view of the settings the widgets need from the shared
//   defaults.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// The keys the settings are saved under, in the App Group's defaults. `SharedStorageMigration` copies all of them.
enum SettingsKey {
    /// The temperature unit's key.
    static let temperatureUnit = "temperatureUnit"
    /// The wind-speed unit's key.
    static let speedUnit = "speedUnit"
    /// The coordinate format's key.
    static let coordinateFormat = "coordinateFormat"
    /// The time display's key (local or UTC).
    static let timeDisplay = "timeDisplay"
    /// The clock format's key (12- or 24-hour).
    static let clock = "clock"
    /// The weather model's key.
    static let weatherModel = "weatherModel"
    /// The ignore-the-Moon setting's key.
    static let ignoreMoonForDeepSky = "ignoreMoonForDeepSky"
    /// The observing options' key.
    static let nightRating = "nightRating"
    /// The evening alert rule's key.
    static let notificationRule = "notificationRule"
    /// The key of the alerts already sent.
    static let sentNightKeys = "sentNightKeys"
    /// The selected place's key.
    static let selectedPlaceID = "selectedPlaceID"
    /// The automatic Bortle class setting's key.
    static let autoBortle = "autoBortle"
    /// The key of whether the refused-location screen has been read.
    static let hasSeenLocationNotice = "hasSeenLocationNotice"

    /// Every key.
    static let all = [
        temperatureUnit, speedUnit, coordinateFormat, timeDisplay, clock, weatherModel, ignoreMoonForDeepSky, nightRating,
        notificationRule, sentNightKeys, selectedPlaceID, autoBortle, hasSeenLocationNotice,
    ]
}

/// The settings the widgets need, read once from the shared defaults. Read-only and free of side effects:
/// the app's `AppSettings` is the only writer.
struct SharedSettingsReader: Sendable {
    /// The wind-speed unit.
    let speedUnit: UnitSpeed
    /// The temperature unit.
    let temperatureUnit: UnitTemperature
    /// Local or UTC times.
    let timeDisplay: TimeDisplay
    /// nil follows the device.
    let clock: ClockFormat?
    /// The weather model.
    let weatherModel: WeatherModel
    /// Rate deep sky by the Sun alone.
    let ignoreMoonForDeepSky: Bool
    /// The observing options.
    let nightRating: NightRatingOptions
    /// The place selected in the app, or nil.
    let selectedPlaceID: UUID?
    /// False until the app has copied its places and settings into the App Group.
    let hasMigrated: Bool

    /// Reads the settings.
    /// - Parameters:
    ///   - defaults: The shared defaults.
    ///   - locale: The locale automatic units follow; the current one by default.
    init(defaults: UserDefaults, locale: Locale = .current) {
        speedUnit = UnitKeys.resolved(UnitKeys.speedUnit(forKey: defaults.string(forKey: SettingsKey.speedUnit)), locale: locale)
        temperatureUnit = UnitKeys.resolved(
            UnitKeys.temperatureUnit(forKey: defaults.string(forKey: SettingsKey.temperatureUnit)), locale: locale
        )
        timeDisplay = defaults.string(forKey: SettingsKey.timeDisplay).flatMap(TimeDisplay.init) ?? .local
        clock = defaults.string(forKey: SettingsKey.clock).flatMap(ClockFormat.init)
        weatherModel = defaults.string(forKey: SettingsKey.weatherModel).flatMap(WeatherModel.init) ?? .bestMatch
        ignoreMoonForDeepSky = defaults.bool(forKey: SettingsKey.ignoreMoonForDeepSky)
        nightRating = NightRatingOptions.saved(in: defaults)
        selectedPlaceID = defaults.string(forKey: SettingsKey.selectedPlaceID).flatMap(UUID.init(uuidString:))
        hasMigrated = defaults.bool(forKey: SharedStorageMigration.flagKey)
    }
}

/// Reading the saved options.
extension NightRatingOptions {
    /// The options saved under `SettingsKey.nightRating`, or the defaults.
    /// - Parameter defaults: The defaults.
    /// - Returns: The options.
    static func saved(in defaults: UserDefaults) -> NightRatingOptions {
        defaults.data(forKey: SettingsKey.nightRating)
            .flatMap { try? JSONDecoder().decode(NightRatingOptions.self, from: $0) } ?? NightRatingOptions()
    }
}

/// Building the iOS and Mac widget content from the shared settings.
extension TonightEntryContent {
    /// The iOS and Mac widget's content: `.setUp` until the app has moved its places and settings into the
    /// App Group, otherwise the place and score settings read from it.
    /// - Parameters:
    ///   - choice: The widget's place choice.
    ///   - places: The current-location place and the saved places.
    ///   - settings: The shared settings.
    ///   - fetch: Fetches a place's forecast.
    ///   - now: The current time.
    /// - Returns: The widget's content.
    static func makeContent(
        choice: WidgetPlaceChoice,
        places: (current: Place?, saved: [Place]),
        settings: SharedSettingsReader,
        fetch: (Coordinate) async throws -> (ForecastBundle, servedFromCacheAfterError: Bool),
        now: Date
    ) async -> TonightEntryContent {
        guard settings.hasMigrated else { return .setUp }
        return await makeContent(
            choice: choice, places: places, appSelected: settings.selectedPlaceID,
            ignoreMoon: settings.ignoreMoonForDeepSky, nightRating: settings.nightRating,
            fetch: { coordinate in
                let (bundle, servedFromCacheAfterError) = try await fetch(coordinate)
                return ForecastResult(bundle: bundle, servedFromCacheAfterError: servedFromCacheAfterError)
            },
            now: now
        )
    }
}
