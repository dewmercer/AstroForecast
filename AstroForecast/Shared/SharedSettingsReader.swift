import AstroForecastKit
import Foundation

/// The keys the settings are saved under, in the App Group's defaults. `SharedStorageMigration` copies all of them.
enum SettingsKey {
    static let temperatureUnit = "temperatureUnit"
    static let speedUnit = "speedUnit"
    static let coordinateFormat = "coordinateFormat"
    static let timeDisplay = "timeDisplay"
    static let clock = "clock"
    static let weatherModel = "weatherModel"
    static let ignoreMoonForDeepSky = "ignoreMoonForDeepSky"
    static let nightRating = "nightRating"
    static let notificationRule = "notificationRule"
    static let sentNightKeys = "sentNightKeys"
    static let selectedPlaceID = "selectedPlaceID"

    static let all = [
        temperatureUnit, speedUnit, coordinateFormat, timeDisplay, clock, weatherModel, ignoreMoonForDeepSky, nightRating,
        notificationRule, sentNightKeys, selectedPlaceID,
    ]
}

/// The settings the widgets need, read once from the shared defaults. Read-only and free of side effects:
/// the app's `AppSettings` is the only writer.
struct SharedSettingsReader: Sendable {
    let speedUnit: UnitSpeed
    let temperatureUnit: UnitTemperature
    let timeDisplay: TimeDisplay
    /// nil follows the device.
    let clock: ClockFormat?
    let weatherModel: WeatherModel
    let ignoreMoonForDeepSky: Bool
    let nightRating: NightRatingOptions
    let selectedPlaceID: UUID?
    /// False until the app has copied its places and settings into the App Group.
    let hasMigrated: Bool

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

extension NightRatingOptions {
    /// The options saved under `SettingsKey.nightRating`, or the defaults.
    static func saved(in defaults: UserDefaults) -> NightRatingOptions {
        defaults.data(forKey: SettingsKey.nightRating)
            .flatMap { try? JSONDecoder().decode(NightRatingOptions.self, from: $0) } ?? NightRatingOptions()
    }
}

extension TonightEntryContent {
    /// The iOS and Mac widget's content: `.setUp` until the app has moved its places and settings into the
    /// App Group, otherwise the place and score settings read from it.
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
